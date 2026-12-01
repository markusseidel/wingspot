// Writing and sending push notifications through Apple's push service (APNs).
// Plain TypeScript with no Deno-only imports, so the API tests can load it with Node.

export interface PushDevice {
  id: string;
  token: string;
  env: "sandbox" | "production";
  locale: string | null;
  /** `ios` or `android`. Missing means `ios`, for rows made before Android existed. */
  platform?: "ios" | "android";
}

/** One row from `claim_notifications`. */
export interface PushRow {
  id: string;
  kind: "follow" | "salute" | "comment" | "checkin" | "tagged" | "mention" | "comment_like" | "tag_copy" | "spot_approved" | "spot_rejected" | "spot_proposed";
  actor_id: string;
  actor_username: string;
  actor_name: string | null;
  checkin_id: string | null;
  subject: string | null;
  snippet: string | null;
  /** For an alert about a new check-in: `spotted`, `flown` or `airport`. */
  checkin_kind?: string | null;
  /** For an airport alert: `spotting`, `departing`, `arriving`, `transit`, `working` or `museum`. */
  visit_context?: string | null;
  /** For an airport alert: the airport's name. */
  airport_name?: string | null;
  devices: PushDevice[];
}

export interface ApnsConfig {
  /** The contents of the `.p8` key file. */
  key: string;
  keyId: string;
  teamId: string;
  /** The app's bundle ID. */
  topic: string;
  /** Where to send, per environment. Tests point this at a fake server. */
  host?: (env: "sandbox" | "production") => string;
}

export interface Rendered {
  title: string;
  body: string;
}

/** German for people whose phone is set to German, English for everyone else. */
export function render(row: PushRow, locale: string | null): Rendered {
  const german = (locale ?? "").toLowerCase().startsWith("de");
  const name = row.actor_name?.trim() || row.actor_username;
  switch (row.kind) {
    case "follow":
      return { title: name, body: german ? "folgt dir jetzt." : "started following you." };
    case "salute": {
      const about = row.subject ? ` (${row.subject})` : "";
      return { title: name, body: german ? `hat deinen Check-in salutiert${about}.` : `saluted your check-in${about}.` };
    }
    case "checkin": {
      const what = row.subject ?? "";
      if (row.checkin_kind === "flown" && what) return { title: name, body: german ? `ist ${what} geflogen.` : `flew ${what}.` };
      if (row.checkin_kind === "spotted" && what) return { title: name, body: german ? `hat ${what} gespottet.` : `spotted ${what}.` };
      if (row.checkin_kind === "airport" && what) {
        const place = row.airport_name?.trim() ? `${what} (${row.airport_name.trim()})` : what;
        return { title: name, body: visitText(row.visit_context, place, german) };
      }
      return { title: name, body: german ? "hat eingecheckt." : "checked in." };
    }
    case "tagged": {
      const what = row.subject ?? "";
      if (what) return { title: name, body: german ? `hat dich bei ${what} markiert.` : `tagged you on ${what}.` };
      return { title: name, body: german ? "hat dich auf einem Check-in markiert." : "tagged you on a check-in." };
    }
    case "mention": {
      const text = (row.snippet ?? "").replace(/\s+/g, " ").trim();
      return { title: name, body: german ? `hat dich erwähnt: „${text}“` : `mentioned you: “${text}”` };
    }
    case "tag_copy": {
      const what = row.subject ?? "";
      if (what) return { title: name, body: german ? `hat deinen Flug ${what} zu seinem Logbuch hinzugefügt.` : `added your flight ${what} to their logbook.` };
      return { title: name, body: german ? "hat deinen Check-in zu seinem Logbuch hinzugefügt." : "added your check-in to their logbook." };
    }
    case "spot_proposed": {
      // Sent to the people who review places. The snippet is the name of the place; the tap opens the review list.
      const place = (row.snippet ?? "").split("\n")[0].trim();
      return { title: place || "Wingspotted", body: german ? `${name} hat diesen Ort vorgeschlagen. Zum Prüfen tippen.` : `${name} suggested this place. Tap to review.` };
    }
    case "spot_approved": {
      const place = (row.snippet ?? "").split("\n")[0].trim();
      return { title: place || "Wingspotted", body: german ? "ist freigegeben. Alle können den Ort jetzt sehen." : "is approved. Everyone can see the place now." };
    }
    case "spot_rejected": {
      const [place, ...rest] = (row.snippet ?? "").split("\n");
      const reason = rest.join(" ").trim();
      const body = german ? "wurde nicht übernommen." : "was not accepted.";
      return { title: place.trim() || "Wingspotted", body: reason ? `${body} ${reason}` : body };
    }
    case "comment_like":
      return { title: name, body: german ? "hat deinen Kommentar salutiert." : "saluted your comment." };
    case "comment": {
      const text = (row.snippet ?? "").replace(/\s+/g, " ").trim();
      return { title: name, body: german ? `hat kommentiert: „${text}“` : `commented: “${text}”` };
    }
  }
}

/** Why someone is at an airport, in a sentence. Without a known reason it just says they checked in. */
function visitText(context: string | null | undefined, place: string, german: boolean): string {
  switch (context) {
    case "spotting": return german ? `spottet am Flughafen ${place}.` : `is spotting at ${place}.`;
    case "departing": return german ? `fliegt ab von ${place}.` : `is departing from ${place}.`;
    case "arriving": return german ? `ist in ${place} gelandet.` : `arrived at ${place}.`;
    case "transit": return german ? `ist in ${place} im Transit.` : `is in transit at ${place}.`;
    case "working": return german ? `arbeitet am Flughafen ${place}.` : `is working at ${place}.`;
    case "museum": return german ? `besucht das Museum am Flughafen ${place}.` : `is visiting the museum at ${place}.`;
    default: return german ? `hat in ${place} eingecheckt.` : `checked in at ${place}.`;
  }
}

/** The app registers a notification category with this name. It holds the text the phone shows instead of the real
 * one while previews are hidden (iPhone Settings > Notifications > Wingspot > Show Previews). */
export const CATEGORY = "WINGSPOT_ACTIVITY";
/** For the alert about someone's new check-in: the app adds a "Salute" action to it, so a long press can salute it. */
export const CHECKIN_CATEGORY = "WINGSPOT_CHECKIN";

/** What the phone gets: the text and just enough to open the right screen. */
export function payload(row: PushRow, locale: string | null): Record<string, unknown> {
  const { title, body } = render(row, locale);
  return {
    aps: {
      alert: { title, body },
      sound: "default",
      category: row.kind === "checkin" ? CHECKIN_CATEGORY : CATEGORY,
      // No thread-id on purpose: a thread per check-in made iOS build a separate stack for each one. Without it,
      // everything from Wingspot stacks as one group, and the person's own grouping setting still applies.
    },
    type: row.kind,
    checkin: row.checkin_id,
    actor: row.actor_id,
  };
}

export const base64url = (bytes: ArrayBuffer | Uint8Array): string => {
  const view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let text = "";
  for (const byte of view) text += String.fromCharCode(byte);
  return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

export const textBytes = (text: string) => new TextEncoder().encode(text);

export async function signingKey(pem: string): Promise<CryptoKey> {
  const body = pem
    .replace(/\\n/g, "\n")
    .replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
}

/**
 * The token that says the server may send. Apple wants a new one no more often than every 20 minutes and refuses
 * one older than an hour, so the time is rounded down to 20 minutes: every call in that window asks for the same iat.
 */
export async function providerToken(config: ApnsConfig, nowSeconds: number): Promise<string> {
  const iat = Math.floor(nowSeconds / 1200) * 1200;
  const header = base64url(textBytes(JSON.stringify({ alg: "ES256", kid: config.keyId })));
  const claims = base64url(textBytes(JSON.stringify({ iss: config.teamId, iat })));
  const input = `${header}.${claims}`;
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" }, await signingKey(config.key), textBytes(input),
  );
  return `${input}.${base64url(signature)}`;
}

/** Where the signed token is kept between runs. Every run starts on a fresh instance, so memory is not enough. */
export interface TokenStore {
  get(): Promise<string | null>;
  save(token: string): Promise<void>;
}

/**
 * The same token for every run for about half an hour (the store decides), so Apple doesn't see a new one each time
 * (issue #435). If the store fails, a new token is signed, which is what happened before.
 */
export async function cachedProviderToken(config: ApnsConfig, nowSeconds: number, store: TokenStore): Promise<string> {
  try {
    const saved = await store.get();
    if (saved) return saved;
  } catch { /* sign a new one */ }
  const fresh = await providerToken(config, nowSeconds);
  try {
    await store.save(fresh);
  } catch { /* the next run signs again */ }
  return fresh;
}

const HOSTS = { sandbox: "https://api.sandbox.push.apple.com", production: "https://api.push.apple.com" };
/** Apple's answers that mean this token will never work again. */
const DEAD_REASONS = new Set(["BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"]);

export type SendResult = { ok: true } | { ok: false; dead: boolean; status: number; reason: string };

export async function sendToDevice(
  config: ApnsConfig, token: string, device: PushDevice, row: PushRow,
  fetchImpl: typeof fetch = fetch,
): Promise<SendResult> {
  const host = (config.host ?? ((env) => HOSTS[env]))(device.env);
  const headers: Record<string, string> = {
    authorization: `bearer ${token}`,
    "apns-topic": config.topic,
    "apns-push-type": "alert",
    "apns-priority": "10",
    "content-type": "application/json",
  };
  // Several salutes on one check-in replace each other on the phone instead of piling up.
  if (row.kind === "salute" && row.checkin_id) headers["apns-collapse-id"] = `salute-${row.checkin_id}`;
  try {
    const response = await fetchImpl(`${host}/3/device/${device.token}`, {
      method: "POST", headers, body: JSON.stringify(payload(row, device.locale)),
    });
    if (response.ok) return { ok: true };
    let reason = "";
    try {
      reason = String((await response.json()).reason ?? "");
    } catch { /* an empty or odd body */ }
    return { ok: false, dead: response.status === 410 || (response.status === 400 && DEAD_REASONS.has(reason)), status: response.status, reason };
  } catch (cause) {
    return { ok: false, dead: false, status: 0, reason: cause instanceof Error ? cause.name : "network" };
  }
}

export interface Outcome {
  id: string;
  /** False puts the row back for another try. */
  delivered: boolean;
  dead: string[];
}

/**
 * Sends every claimed row to each of its devices. A row counts as delivered if at least one device got it, or if
 * there is nothing left to send to (no devices, or only dead ones). It goes back only when every send failed for
 * a reason that may pass, such as Apple being unreachable.
 */
export async function deliver(
  rows: PushRow[], config: ApnsConfig | null, nowSeconds: number, fetchImpl: typeof fetch = fetch,
  android: AndroidSender | null = null,
  appleToken: (config: ApnsConfig, nowSeconds: number) => Promise<string> = providerToken,
): Promise<Outcome[]> {
  const wantsApple = config !== null && rows.some((row) => row.devices.some((d) => (d.platform ?? "ios") === "ios"));
  const token = wantsApple ? await appleToken(config, nowSeconds) : "";
  const androidToken = android !== null && rows.some((row) => row.devices.some((d) => d.platform === "android"))
    ? await android.token(nowSeconds, fetchImpl)
    : null;
  const outcomes: Outcome[] = [];
  for (const row of rows) {
    const dead: string[] = [];
    let sent = 0;
    let retryable = 0;
    for (const device of row.devices) {
      let result: SendResult;
      if (device.platform === "android") {
        if (!android) continue; // Firebase isn't set up: nothing can be sent to this phone yet
        if (androidToken === null) { retryable++; continue; }
        result = await android.send(androidToken, device, row, fetchImpl);
      } else {
        if (!config) continue;
        result = await sendToDevice(config, token, device, row, fetchImpl);
      }
      if (result.ok) sent++;
      else if (result.dead) dead.push(device.id);
      else {
        retryable++;
        // Only the status and the service's reason, never the token or the text.
        console.error(`push not sent: status ${result.status} ${result.reason}`);
      }
    }
    outcomes.push({ id: row.id, delivered: sent > 0 || retryable === 0, dead });
  }
  return outcomes;
}

/** Sends to Android phones. Kept as an interface so this file doesn't depend on fcm.ts. */
export interface AndroidSender {
  token(nowSeconds: number, fetchImpl: typeof fetch): Promise<string | null>;
  send(token: string, device: PushDevice, row: PushRow, fetchImpl: typeof fetch): Promise<SendResult>;
}
