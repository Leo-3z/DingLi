#!/usr/bin/env node

import http from "node:http";

const PORT = Number(process.env.PORT || 8787);
const APP_KEY = process.env.DINGTALK_APP_KEY || "";
const APP_SECRET = process.env.DINGTALK_APP_SECRET || "";
const OPERATOR_USER_ID = process.env.DINGTALK_OPERATOR_USER_ID || "";
const GATEWAY_TOKEN = process.env.GATEWAY_TOKEN || "";
const DAY_MS = 86_400_000;

let cachedToken = null;
let cachedTokenExpiresAt = 0;

function sendJSON(response, status, payload) {
  const body = JSON.stringify(payload);
  response.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(body),
  });
  response.end(body);
}

function formEncode(value) {
  return encodeURIComponent(String(value))
    .replace(/%20/g, "+")
    .replace(/[!'()*]/g, (char) => `%${char.charCodeAt(0).toString(16).toUpperCase()}`);
}

async function readJSON(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 64 * 1024) {
      throw new Error("Request body is too large");
    }
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}");
}

async function getAccessToken() {
  if (cachedToken && Date.now() < cachedTokenExpiresAt) {
    return cachedToken;
  }
  const url = new URL("https://oapi.dingtalk.com/gettoken");
  url.searchParams.set("appkey", APP_KEY);
  url.searchParams.set("appsecret", APP_SECRET);
  const response = await fetch(url);
  const payload = await response.json();
  if (!response.ok || payload.errcode !== 0 || !payload.access_token) {
    throw new Error(`DingTalk token error ${payload.errcode ?? response.status}: ${payload.errmsg ?? "unknown"}`);
  }
  cachedToken = payload.access_token;
  cachedTokenExpiresAt = Date.now() + Math.max(300, (payload.expires_in || 7200) - 300) * 1000;
  return cachedToken;
}

async function postForm(path, fields) {
  const token = await getAccessToken();
  const url = new URL(path, "https://oapi.dingtalk.com");
  url.searchParams.set("access_token", token);
  const response = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded; charset=utf-8" },
    body: Object.entries(fields).map(([key, value]) => `${formEncode(key)}=${formEncode(value)}`).join("&"),
  });
  const payload = await response.json();
  if (!response.ok || (payload.errcode !== undefined && payload.errcode !== 0) || payload.success === false) {
    throw new Error(`DingTalk API error ${payload.errcode ?? response.status}: ${payload.errmsg ?? "unknown"}`);
  }
  return payload;
}

function parseClock(value, across = 0) {
  if (!value) return null;
  const clock = String(value).trim().split(/\s+/).pop();
  const parts = clock.split(":").map(Number);
  if (parts.length < 2 || !Number.isFinite(parts[0]) || !Number.isFinite(parts[1])) return null;
  const totalMinutes = across * 1440 + parts[0] * 60 + parts[1];
  const minutes = ((totalMinutes % 1440) + 1440) % 1440;
  return {
    clock: `${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`,
    dayOffset: Math.floor(totalMinutes / 1440),
    totalMinutes,
  };
}

function detailToSegments(detail) {
  const segments = [];
  const rests = [];
  let computedMinutes = 0;
  for (const section of detail.sections || []) {
    const punches = section.punches || [];
    const start = punches.find((item) => String(item.check_type).toLowerCase() === "onduty");
    const end = [...punches].reverse().find((item) => String(item.check_type).toLowerCase() === "offduty");
    const parsedStart = parseClock(start?.check_time, start?.across || 0);
    const parsedEnd = parseClock(end?.check_time, end?.across || 0);
    if (parsedStart || parsedEnd) {
      if (parsedStart && parsedEnd && parsedEnd.totalMinutes > parsedStart.totalMinutes) {
        computedMinutes += parsedEnd.totalMinutes - parsedStart.totalMinutes;
      }
      segments.push({
        start: parsedStart?.clock || null,
        end: parsedEnd?.clock || null,
        startDayOffset: parsedStart?.dayOffset || 0,
        endDayOffset: parsedEnd?.dayOffset || 0,
      });
    }

    const sectionRests = section.rests || [];
    const restStart = sectionRests.find((item) => String(item.check_type).toLowerCase() === "onduty");
    const restEnd = [...sectionRests].reverse().find((item) => String(item.check_type).toLowerCase() === "offduty");
    const parsedRestStart = parseClock(restStart?.check_time, restStart?.across || 0);
    const parsedRestEnd = parseClock(restEnd?.check_time, restEnd?.across || 0);
    if (parsedRestStart || parsedRestEnd) {
      rests.push({
        start: parsedRestStart?.clock || null,
        end: parsedRestEnd?.clock || null,
        startDayOffset: parsedRestStart?.dayOffset || 0,
        endDayOffset: parsedRestEnd?.dayOffset || 0,
      });
    }
  }
  return { segments, rests, computedMinutes };
}

async function loadShifts(userID, operatorUserID, from, to) {
  const schedules = [];
  for (let cursor = from; cursor < to; cursor += 7 * DAY_MS) {
    const next = Math.min(cursor + 7 * DAY_MS, to);
    const payload = await postForm("/topapi/attendance/schedule/shift/listbydays", {
      op_user_id: operatorUserID,
      userids: userID,
      from_date_time: cursor,
      to_date_time: next - 1,
    });
    schedules.push(...(payload.result || []));
  }

  const shiftIDs = [...new Set(schedules.flatMap((item) => item.shift_ids || []).map(String))];
  const details = new Map();
  for (const shiftID of shiftIDs) {
    const payload = await postForm("/topapi/attendance/shift/query", {
      op_user_id: operatorUserID,
      shift_id: shiftID,
    });
    if (payload.result) details.set(String(shiftID), payload.result);
  }

  return schedules.flatMap((schedule) => {
    const date = String(schedule.work_date || "").slice(0, 10);
    const ids = (schedule.shift_ids || []).map(String);
    const detailsForDay = ids.map((id) => details.get(id)).filter(Boolean);
    const names = (schedule.shift_names || []).filter(Boolean);
    if (!date) return [];
    const name = names.length
      ? names.join(" + ")
      : detailsForDay.map((detail) => detail.name).filter(Boolean).join(" + ");
    if (!name && !detailsForDay.length) return [];

    const segments = [];
    const rests = [];
    let workMinutes = 0;
    let hasWorkMinutes = false;
    for (const detail of detailsForDay) {
      const normalized = detailToSegments(detail);
      segments.push(...normalized.segments);
      rests.push(...normalized.rests);
      const configured = detail.shift_setting?.work_time_minutes;
      if (Number.isFinite(configured) && configured >= 0) {
        workMinutes += configured;
        hasWorkMinutes = true;
      } else if (normalized.computedMinutes > 0) {
        workMinutes += normalized.computedMinutes;
        hasWorkMinutes = true;
      }
    }
    const isRest = segments.length === 0 && (name.includes("休") || detailsForDay.some((detail) => !(detail.sections || []).length));
    return [{
      id: `${schedule.userid || userID}-${date}-${ids.join("-") || name}`,
      date,
      name: name || "排班",
      isRest,
      workMinutes: hasWorkMinutes ? workMinutes : null,
      segments,
      rests,
    }];
  });
}

const server = http.createServer(async (request, response) => {
  try {
    const url = new URL(request.url || "/", `http://${request.headers.host || "localhost"}`);
    if (request.method === "GET" && url.pathname === "/health") {
      sendJSON(response, 200, { ok: true });
      return;
    }
    if (request.method !== "POST" || url.pathname !== "/shifts") {
      sendJSON(response, 404, { error: "Not found" });
      return;
    }
    if (GATEWAY_TOKEN && request.headers.authorization !== `Bearer ${GATEWAY_TOKEN}`) {
      sendJSON(response, 401, { error: "Unauthorized" });
      return;
    }
    if (!APP_KEY || !APP_SECRET) {
      sendJSON(response, 500, { error: "DINGTALK_APP_KEY and DINGTALK_APP_SECRET are required" });
      return;
    }

    const body = await readJSON(request);
    const userID = String(body.userId || "").trim();
    const operatorUserID = OPERATOR_USER_ID || String(body.operatorUserId || "").trim();
    const from = Number(body.from);
    const to = Number(body.to);
    if (!userID || !operatorUserID) {
      sendJSON(response, 400, { error: "userId and operatorUserId are required" });
      return;
    }
    if (!Number.isFinite(from) || !Number.isFinite(to) || from >= to) {
      sendJSON(response, 400, { error: "Invalid from/to range" });
      return;
    }
    if (to - from > 62 * DAY_MS) {
      sendJSON(response, 400, { error: "Range must not exceed 62 days" });
      return;
    }

    const shifts = await loadShifts(userID, operatorUserID, from, to);
    sendJSON(response, 200, { shifts });
  } catch (error) {
    console.error(error);
    sendJSON(response, 502, { error: error instanceof Error ? error.message : String(error) });
  }
});

server.listen(PORT, "0.0.0.0", () => {
  console.log(`DingTalk shift gateway listening on http://0.0.0.0:${PORT}`);
});
