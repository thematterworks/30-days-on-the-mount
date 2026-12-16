import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { badRequest, getMobileParticipant, readJson, unauthorized } from "@/lib/mobile";
import { getSupabaseAdmin } from "@/lib/supabase/server";

const HEX_TOKEN = /^[0-9a-f]{32,200}$/i;

/**
 * The running Live Activity's update token, for the day it shows: lets the
 * server move the card to the evening and take it down at midnight. Only for
 * a device this participant has already registered.
 */
export async function POST(request: NextRequest) {
  const participant = await getMobileParticipant(request);
  if (!participant) return unauthorized();

  const body = await readJson(request);
  const apnsToken = typeof body.apnsToken === "string" ? body.apnsToken.toLowerCase() : "";
  const activityToken = typeof body.activityToken === "string" ? body.activityToken.toLowerCase() : "";
  const dayNumber = typeof body.dayNumber === "number" ? body.dayNumber : NaN;
  if (!HEX_TOKEN.test(apnsToken) || !HEX_TOKEN.test(activityToken) || !Number.isInteger(dayNumber) || dayNumber < 0 || dayNumber > 31) {
    return badRequest("Invalid Live Activity token.");
  }

  const { error } = await getSupabaseAdmin()
    .from("devices")
    .update({ activity_token: activityToken, activity_day: dayNumber, updated_at: new Date().toISOString() })
    .eq("apns_token", apnsToken)
    .eq("phone_number", participant.phone_number);
  if (error) return NextResponse.json({ error: "Couldn't save the Live Activity." }, { status: 500 });
  return NextResponse.json({ ok: true });
}
