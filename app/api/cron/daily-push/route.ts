import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { env } from "@/lib/env";
import { getSupabaseAdmin } from "@/lib/supabase/server";
import { bareDayTitle, deliverProgramMessage, isUnsubscribedRecipientError } from "@/lib/messaging";
import { sendCurriculumEmail } from "@/lib/email";
import { getEmailTheme } from "@/lib/system-config";
import { cleanupExpiredMagicLinks, mintMagicLink } from "@/lib/participant-auth";
import { decideDayTurnover } from "@/lib/timezone";
import { endDayCards } from "@/lib/live-activity";

export const maxDuration = 300;

/**
 * Daily push: runs hourly (scheduled from Supabase pg_cron). For every active
 * participant it does one of two things, per decideDayTurnover:
 *
 *  - On the first run after their local midnight, advances current_day to the
 *    next day, quietly. The day turns over at midnight, in the app and the
 *    widgets alike.
 *  - Once their morning hour comes, sends that day's morning message
 *    (notification, and text or email where they chose them).
 *
 * Each is at most once per participant per local day: last_push_on guards
 * the advance, morning_due_on the morning message.
 */
export async function GET(request: NextRequest) {
  const authHeader = request.headers.get("authorization");
  if (authHeader !== `Bearer ${env.CRON_SECRET}`) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  const supabase = getSupabaseAdmin();

  const { data: activeUsers, error } = await supabase
    .from("users")
    .select("*")
    .eq("status", "active")
    .gte("current_day", 0)
    .lte("current_day", 31);

  if (error) {
    return NextResponse.json({ error: error.message }, { status: 500 });
  }

  const now = new Date();
  // Fetched once, outside the per-user loop below — same system_config row
  // for every recipient, so there's no reason to re-fetch it per send.
  const emailTheme = await getEmailTheme();

  // Housekeeping: prune long-expired magic links once per run (cheap, and
  // daily-push runs hourly regardless of whether anyone is due).
  await cleanupExpiredMagicLinks();

  let eligible = 0;
  let processed = 0;
  let succeeded = 0;
  let failed = 0;
  let completed = 0;
  let autoOptedOut = 0;
  let advanced = 0;
  let missingGuardColumn = 0;
  let emailsSent = 0;
  let emailsFailed = 0;
  let emailsSkipped = 0;
  let linksAppended = 0;

  for (const user of activeUsers ?? []) {
    eligible += 1;

    // See decideDayTurnover: the day advances on the first run after the
    // participant's local midnight, and the morning message follows at their
    // morning hour. Activation stamps last_push_on with the signup date and
    // leaves morning_due_on empty, so nobody advances or is sent a morning
    // message on the day they arrive.
    const decision = decideDayTurnover({
      now,
      timezone: user.timezone,
      preferredHour: user.preferred_delivery_hour,
      lastPushOn: user.last_push_on,
      morningDueOn: user.morning_due_on,
    });
    if (decision.reason === "missing-guard-column") missingGuardColumn += 1;
    const localDate = decision.localDate;
    if (!localDate || (!decision.advance && !decision.sendMorning)) continue;

    processed += 1;

    if (decision.advance) {
      const nextDay = user.current_day + 1;
      const { data: next } = await supabase
        .from("curriculum_days")
        .select("day_number")
        .eq("day_number", nextDay)
        .maybeSingle();

      if (!next) {
        // curriculum_days is keyed 0-31 — no row for nextDay means the
        // participant just finished the last day (31).
        await supabase.from("users").update({ status: "completed" }).eq("phone_number", user.phone_number);
        await endDayCards(user.phone_number).catch((error) => console.error("Couldn't end Live Activity", error));
        completed += 1;
        continue;
      }

      // evening_completed: true closes out any unanswered evening check-in
      // from the day just ended — otherwise a stale evening_sent_at /
      // evening_completed=false pair would route the participant's next reply
      // (to the new day) through the evening pastoral-care persona.
      await supabase
        .from("users")
        .update({ current_day: nextDay, evening_completed: true, last_push_on: localDate, morning_due_on: localDate })
        .eq("phone_number", user.phone_number);
      // Yesterday's Lock Screen card comes down with the day.
      await endDayCards(user.phone_number).catch((error) => console.error("Couldn't end Live Activity", error));
      advanced += 1;
      continue;
    }

    // The morning message for the day they're on, opened at midnight.
    const day = user.current_day;
    const { data: curriculumDay } = await supabase
      .from("curriculum_days")
      .select("template_name, title, fallback_text, hook_text, morning_push_text")
      .eq("day_number", day)
      .maybeSingle();

    if (!curriculumDay) {
      await supabase.from("users").update({ morning_due_on: null }).eq("phone_number", user.phone_number);
      continue;
    }

    let smsBody = `${curriculumDay.title}\n\n${curriculumDay.fallback_text}`;

    // Every daily SMS carries a fresh magic link (a persistent 30-day key,
    // per lib/participant-auth.ts), deep-linked to the day so the participant
    // lands on today's reading rather than the journey index. (WhatsApp is
    // retired; a legacy whatsapp row's fixed template can't carry a URL.)
    if (user.channel === "sms") {
      const link = await mintMagicLink(user.phone_number, day);
      if (link) {
        smsBody += `\n\nStep into today in the app: ${link.url}`;
        linksAppended += 1;
      }
    }

    const result = await deliverProgramMessage({
      user,
      whatsappTemplateName: curriculumDay.template_name,
      smsBody,
      notification: {
        title: `Day ${day} · ${bareDayTitle(curriculumDay.title)}`,
        body: curriculumDay.morning_push_text?.trim() || curriculumDay.hook_text?.trim() || "Today's invitation is waiting.",
        link: `mount://day/${day}`,
        dayNumber: day,
        collapseId: `day-${day}`,
      },
    });

    await supabase.from("message_logs").insert({
      phone_number: user.phone_number,
      direction: "outbound",
      message_type: "template",
      message_body: `[template:${curriculumDay.template_name}]`,
      provider_message_id: result.messageId,
      status: result.ok ? "sent" : "failed",
      channel: result.channel,
    });

    if (!result.ok) {
      failed += 1;
      // Twilio already knows this participant opted out even though our
      // webhook never saw their STOP — reconcile instead of retrying them
      // (and re-sending to an opted-out recipient) on every run from here on.
      if (isUnsubscribedRecipientError(result)) {
        await supabase.from("users").update({ status: "opted_out" }).eq("phone_number", user.phone_number);
        autoOptedOut += 1;
      }
      continue;
    }

    succeeded += 1;
    await supabase.from("users").update({ morning_due_on: null }).eq("phone_number", user.phone_number);

    if (user.wants_email && user.email_address) {
      const emailResult = await sendCurriculumEmail({
        to: user.email_address,
        dayTitle: curriculumDay.title,
        dayText: curriculumDay.fallback_text,
        theme: emailTheme,
      });
      if (emailResult.skipped) {
        emailsSkipped += 1;
      } else if (emailResult.ok) {
        emailsSent += 1;
      } else {
        emailsFailed += 1;
      }
    }
  }

  return NextResponse.json({
    eligible,
    processed,
    succeeded,
    failed,
    completed,
    autoOptedOut,
    advanced,
    // Non-zero means migration 0015 or 0030 has not been applied and no day
    // is turning over. Deliberately fail-closed — see decideDayTurnover.
    missingGuardColumn,
    emailsSent,
    emailsFailed,
    emailsSkipped,
    linksAppended,
  });
}
