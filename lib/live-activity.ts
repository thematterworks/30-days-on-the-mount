import "server-only";
import http2 from "node:http2";
import { HOSTS, apnsConfig, providerToken } from "@/lib/apns";
import { getSupabaseAdmin } from "@/lib/supabase/server";
import type { DeviceRow } from "@/lib/supabase/types";

/**
 * The day's Live Activity, driven from the server (the app's
 * DayActivityAttributes). The phone hands over two kinds of token: a
 * push-to-start token (devices.live_activity_token), which lets the evening
 * check-in start the evening card, and the running card's own update token
 * (devices.activity_token, for activity_day), which lets the server update it
 * and end it at midnight.
 */

type ContentState = { phase: "carrying" | "eveningCheckIn" | "rested"; prompt: string | null };

export type EveningCard = {
  dayNumber: number;
  totalDays: number;
  title: string;
  practiceTitle: string;
  scriptureReference: string | null;
  prompt: string;
  /** Unix seconds: the next local midnight, when the card goes out of date. */
  staleAt: number;
};

type Outcome = { ok: true } | { ok: false; status: number; reason: string };

function push(
  client: http2.ClientHttp2Session,
  token: string,
  jwt: string,
  topic: string,
  aps: Record<string, unknown>,
): Promise<Outcome> {
  return new Promise((resolve) => {
    const request = client.request({
      ":method": "POST",
      ":path": `/3/device/${token}`,
      authorization: `bearer ${jwt}`,
      "apns-topic": `${topic}.push-type.liveactivity`,
      "apns-push-type": "liveactivity",
      "apns-priority": "10",
    });
    let status = 0;
    let body = "";
    request.setEncoding("utf8");
    request.on("response", (headers) => {
      status = Number(headers[":status"]);
    });
    request.on("data", (chunk: string) => {
      body += chunk;
    });
    request.on("end", () => {
      if (status === 200) return resolve({ ok: true });
      let reason = "Unknown";
      try {
        reason = (JSON.parse(body) as { reason?: string }).reason ?? reason;
      } catch {}
      resolve({ ok: false, status, reason });
    });
    request.on("error", (error) => resolve({ ok: false, status: 0, reason: error.message }));
    request.end(JSON.stringify({ aps }));
  });
}

/** Runs one push per device, grouped by APNs environment. */
async function forDevices(
  devices: DeviceRow[],
  build: (device: DeviceRow) => { token: string; aps: Record<string, unknown> } | null,
  after: (device: DeviceRow, outcome: Outcome) => Promise<void>,
): Promise<number> {
  const settings = apnsConfig();
  if (!settings) return 0;
  let jwt: string;
  try {
    jwt = providerToken(settings.keyId, settings.teamId, settings.privateKey);
  } catch (error) {
    console.error("APNs key couldn't sign a provider token — check APNS_PRIVATE_KEY", error);
    return 0;
  }

  let delivered = 0;
  for (const environment of ["production", "development"] as const) {
    const jobs = devices
      .filter((device) => device.environment === environment)
      .map((device) => ({ device, request: build(device) }))
      .filter((job): job is { device: DeviceRow; request: { token: string; aps: Record<string, unknown> } } => job.request !== null);
    if (!jobs.length) continue;

    const client = http2.connect(HOSTS[environment]);
    client.on("error", (error) => console.error(`APNs ${environment} connection error`, error));
    try {
      const outcomes = await Promise.all(
        jobs.map(({ request }) => push(client, request.token, jwt, settings.topic, request.aps)),
      );
      for (const [index, outcome] of outcomes.entries()) {
        if (outcome.ok) delivered += 1;
        else console.error(`APNs rejected a Live Activity push: ${outcome.status} ${outcome.reason}`);
        await after(jobs[index].device, outcome);
      }
    } finally {
      client.close();
    }
  }
  return delivered;
}

function isDeadToken(outcome: Outcome): boolean {
  return !outcome.ok && (outcome.status === 410 || outcome.reason === "BadDeviceToken");
}

/**
 * The evening card: updates the day's running card where there is one, and
 * starts a new one elsewhere (iOS ends a card eight hours after it starts,
 * so the morning's is usually gone by evening). Silent: the evening
 * notification lights the screen. Returns how many phones accepted it.
 */
export async function showEveningCard(phoneNumber: string, card: EveningCard): Promise<number> {
  if (!apnsConfig()) return 0;
  const supabase = getSupabaseAdmin();
  const { data: devices } = await supabase.from("devices").select("*").eq("phone_number", phoneNumber);
  if (!devices?.length) return 0;

  const now = Math.floor(Date.now() / 1000);
  const state: ContentState = { phase: "eveningCheckIn", prompt: card.prompt };

  return forDevices(
    devices,
    (device) => {
      if (device.activity_token && device.activity_day === card.dayNumber) {
        return {
          token: device.activity_token,
          aps: { timestamp: now, event: "update", "content-state": state, "stale-date": card.staleAt },
        };
      }
      if (device.live_activity_token) {
        return {
          token: device.live_activity_token,
          aps: {
            timestamp: now,
            event: "start",
            "content-state": state,
            "stale-date": card.staleAt,
            "attributes-type": "DayActivityAttributes",
            attributes: {
              dayNumber: card.dayNumber,
              totalDays: card.totalDays,
              title: card.title,
              practiceTitle: card.practiceTitle,
              ...(card.scriptureReference ? { scriptureReference: card.scriptureReference } : {}),
            },
          },
        };
      }
      return null;
    },
    async (device, outcome) => {
      if (!isDeadToken(outcome)) return;
      // A stale update token: forget it, so tomorrow starts a fresh card.
      const usedUpdate = device.activity_token && device.activity_day === card.dayNumber;
      await supabase
        .from("devices")
        .update(usedUpdate ? { activity_token: null, activity_day: null } : { live_activity_token: null })
        .eq("apns_token", device.apns_token);
    },
  );
}

/** Midnight: takes yesterday's card off every phone that still shows one. */
export async function endDayCards(phoneNumber: string): Promise<void> {
  if (!apnsConfig()) return;
  const supabase = getSupabaseAdmin();
  const { data: devices } = await supabase
    .from("devices")
    .select("*")
    .eq("phone_number", phoneNumber)
    .not("activity_token", "is", null);
  if (!devices?.length) return;

  const now = Math.floor(Date.now() / 1000);
  await forDevices(
    devices,
    (device) =>
      device.activity_token
        ? {
            token: device.activity_token,
            aps: {
              timestamp: now,
              event: "end",
              "content-state": { phase: "rested", prompt: null } satisfies ContentState,
              "dismissal-date": now,
            },
          }
        : null,
    async (device) => {
      // Ended or already gone: either way, it's no longer this phone's card.
      await supabase.from("devices").update({ activity_token: null, activity_day: null }).eq("apns_token", device.apns_token);
    },
  );
}
