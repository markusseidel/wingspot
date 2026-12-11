// Calls the Edge Functions on the local Supabase stack and checks real responses against
// contracts/openapi.yaml. Run from this folder after `supabase start`: npm test
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { after, before, describe, test } from "node:test";
import Ajv2020 from "ajv/dist/2020.js";
import addFormats from "ajv-formats";
import { parse } from "yaml";

const root = new URL("../", import.meta.url).pathname;
const status = JSON.parse(execFileSync("supabase", ["status", "--workdir", root, "-o", "json"], { encoding: "utf8" }));
const API = status.API_URL;
const SERVICE_KEY = status.SERVICE_ROLE_KEY;
const ANON_KEY = status.ANON_KEY;

// These tests write data, so never let them near a hosted project.
assert.match(API, /^http:\/\/127\.0\.0\.1:/, "API tests must only run against the local stack");

const spec = parse(readFileSync(new URL("../../contracts/openapi.yaml", import.meta.url), "utf8"));
const ajv = new Ajv2020({ strict: false, allErrors: true });
addFormats(ajv);
ajv.addSchema(spec, "openapi");

function assertMatches(schemaName, body) {
  const validate = ajv.compile({ $ref: `openapi#/components/schemas/${schemaName}` });
  assert.ok(validate(body), `${schemaName}: ${ajv.errorsText(validate.errors)}\n${JSON.stringify(body)}`);
}

async function call(path, { method = "GET", token, body, rawBody } = {}) {
  const response = await fetch(`${API}/functions${path}`, {
    method,
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(body !== undefined || rawBody !== undefined ? { "Content-Type": "application/json" } : {}),
    },
    body: rawBody ?? (body === undefined ? undefined : JSON.stringify(body)),
  });
  const text = await response.text();
  return { status: response.status, body: text ? JSON.parse(text) : null };
}

/** Reads or writes directly as the service role, to set up and verify what the API did. */
async function service(path, { method = "GET", body } = {}) {
  const response = await fetch(`${API}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  assert.ok(response.ok, `service ${method} ${path}: ${response.status} ${text}`);
  return text ? JSON.parse(text) : null;
}

async function signUp() {
  const response = await fetch(`${API}/auth/v1/signup`, {
    method: "POST",
    headers: { apikey: ANON_KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ email: `${randomUUID()}@example.test`, password: randomUUID() }),
  });
  const session = await response.json();
  assert.equal(response.status, 200, JSON.stringify(session));
  return { token: session.access_token, id: session.user.id };
}

function assertError(response, status) {
  assert.equal(response.status, status, JSON.stringify(response.body));
  assertMatches("Error", response.body);
}

const device = (overrides = {}) => ({
  id: randomUUID(),
  platform: "ios",
  push_token: randomUUID(),
  push_env: "sandbox",
  app_version: "0.1.0",
  os_version: "18.0",
  locale: "de-DE",
  ...overrides,
});

describe("GET /v1/config", () => {
  test("is public and matches the contract", async () => {
    const response = await call("/v1/config");
    assert.equal(response.status, 200);
    assertMatches("Config", response.body);
    assert.equal(response.body.min_version.ios, "0.3.0");
    assert.equal(response.body.min_version.android, "0.3.0");
  });

  test("rejects other methods", async () => {
    assertError(await call("/v1/config", { method: "POST", body: {} }), 405);
  });
});

describe("GET /v1/refdata/manifest", () => {
  const snapshots = "refdata_snapshots?id=gt.0";
  before(() => service(snapshots, { method: "DELETE" }));
  after(() => service(snapshots, { method: "DELETE" }));

  test("returns 404 until a snapshot is published", async () => {
    assertError(await call("/v1/refdata/manifest"), 404);
  });

  test("returns the newest snapshot", async () => {
    const snapshot = (dataVersion, sha) => ({
      schema_version: 1, data_version: dataVersion, url: `https://example.test/${dataVersion}.sqlite`,
      sha256: sha.repeat(64), size_bytes: 1024,
    });
    await service("refdata_snapshots", { method: "POST", body: snapshot("old", "a") });
    await service("refdata_snapshots", { method: "POST", body: snapshot("new", "b") });

    const response = await call("/v1/refdata/manifest");
    assert.equal(response.status, 200);
    assertMatches("RefdataManifest", response.body);
    assert.equal(response.body.data_version, "new");
  });
});

describe("authentication", () => {
  const protectedCalls = [
    ["POST /v1/devices", "/v1/devices", { method: "POST", body: device() }],
    ["DELETE /v1/devices/{id}", `/v1/devices/${randomUUID()}`, { method: "DELETE" }],
    ["GET /v1/me/entitlements", "/v1/me/entitlements", {}],
    ["POST /v1/checkins", "/v1/checkins", { method: "POST", body: { checkins: [{ id: randomUUID() }] } }],
    ["GET /v1/me/progress", "/v1/me/progress", {}],
    ["POST /v1/me/apple", "/v1/me/apple", { method: "POST", body: { code: "x" } }],
  ];
  for (const [name, path, options] of protectedCalls) {
    test(`${name} needs a token`, async () => {
      assertError(await call(path, options), 401);
    });
    test(`${name} rejects an invalid token`, async () => {
      assertError(await call(path, { ...options, token: "not-a-token" }), 401);
    });
    test(`${name} rejects the anon key as a user`, async () => {
      assertError(await call(path, { ...options, token: ANON_KEY }), 401);
    });
  }
});

describe("devices", () => {
  let alice, bob;
  before(async () => {
    alice = await signUp();
    bob = await signUp();
  });

  test("registers a device and matches the contract", async () => {
    const body = device();
    const response = await call("/v1/devices", { method: "POST", token: alice.token, body });
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assertMatches("Device", response.body);
    assert.equal(response.body.id, body.id);
    assert.equal(response.body.user_id, undefined, "must not expose user_id");

    const [row] = await service(`devices?id=eq.${body.id}`);
    assert.equal(row.user_id, alice.id);
  });

  test("minimal Android registration is valid", async () => {
    const body = { id: randomUUID(), platform: "android", app_version: "0.1.0" };
    const response = await call("/v1/devices", { method: "POST", token: alice.token, body });
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assertMatches("Device", response.body);
    assert.equal(response.body.push_token, null);
  });

  test("registering again updates the same device", async () => {
    const body = device();
    await call("/v1/devices", { method: "POST", token: alice.token, body });
    const response = await call("/v1/devices", {
      method: "POST", token: alice.token, body: { ...body, app_version: "0.2.0" },
    });
    assert.equal(response.status, 200);
    assert.equal(response.body.app_version, "0.2.0");
    assert.equal((await service(`devices?id=eq.${body.id}`)).length, 1);
  });

  test("a push token moves to the latest account", async () => {
    const pushToken = randomUUID();
    const first = device({ push_token: pushToken });
    const second = device({ push_token: pushToken });
    await call("/v1/devices", { method: "POST", token: alice.token, body: first });
    const response = await call("/v1/devices", { method: "POST", token: bob.token, body: second });
    assert.equal(response.status, 200, JSON.stringify(response.body));

    const rows = await service(`devices?push_token=eq.${pushToken}`);
    assert.deepEqual(rows.map((row) => [row.id, row.user_id]), [[second.id, bob.id]]);
  });

  const invalidBodies = {
    "an invalid id": device({ id: "nope" }),
    "an unknown platform": device({ platform: "web" }),
    "no app version": { id: randomUUID(), platform: "ios" },
    "an unknown push environment": device({ push_env: "staging" }),
    "a push environment on Android": device({ platform: "android", push_env: "production" }),
    "an empty push token": device({ push_token: "" }),
    "a non-string locale": device({ locale: 42 }),
    "an oversized push token": device({ push_token: "x".repeat(5000) }),
    "an array": [],
  };
  for (const [name, body] of Object.entries(invalidBodies)) {
    test(`rejects ${name}`, async () => {
      assertError(await call("/v1/devices", { method: "POST", token: alice.token, body }), 400);
    });
  }

  test("rejects a body that isn't JSON", async () => {
    assertError(await call("/v1/devices", { method: "POST", token: alice.token, rawBody: "{oops" }), 400);
  });

  test("rejects an invalid id on delete", async () => {
    assertError(await call("/v1/devices/nope", { method: "DELETE", token: alice.token }), 400);
  });

  test("deletes your own device, repeatedly", async () => {
    const body = device();
    await call("/v1/devices", { method: "POST", token: alice.token, body });
    assert.equal((await call(`/v1/devices/${body.id}`, { method: "DELETE", token: alice.token })).status, 204);
    assert.deepEqual(await service(`devices?id=eq.${body.id}`), []);
    assert.equal((await call(`/v1/devices/${body.id}`, { method: "DELETE", token: alice.token })).status, 204);
  });

  test("cannot delete another user's device", async () => {
    const body = device();
    await call("/v1/devices", { method: "POST", token: alice.token, body });
    assert.equal((await call(`/v1/devices/${body.id}`, { method: "DELETE", token: bob.token })).status, 204);
    assert.equal((await service(`devices?id=eq.${body.id}`)).length, 1, "the device must still exist");
  });

  test("rejects other methods", async () => {
    assertError(await call("/v1/devices", { token: alice.token }), 405);
  });
});

/** A tiny JPEG shell: just enough segments for the server to read its size. */
const jpeg = (...segments) => Buffer.from([0xff, 0xd8, ...segments.flat(), 0xff, 0xd9]);
const JFIF = [0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00];
const SOF = [0xff, 0xc0, 0x00, 0x0b, 0x08, 0x02, 0x58, 0x03, 0x20, 0x01, 0x01, 0x11, 0x00]; // 800 x 600
const EXIF = [0xff, 0xe1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00];
const ICC = [0xff, 0xe2, 0x00, 0x04, 0x49, 0x43];

describe("PUT /v1/checkins/{id}/photos/{id}", () => {
  let alice;
  let bob;
  let checkin;
  const checkinsToClean = [];
  const put = async (user, checkinId, photoId, body, type = "image/jpeg") => {
    const response = await fetch(`${API}/functions/v1/checkins/${checkinId}/photos/${photoId}`, {
      method: "PUT",
      headers: { ...(user ? { Authorization: `Bearer ${user.token}` } : {}), "Content-Type": type },
      body,
    });
    const text = await response.text();
    return { status: response.status, body: text ? JSON.parse(text) : null };
  };

  before(async () => {
    alice = await signUp();
    bob = await signUp();
    checkin = randomUUID();
    checkinsToClean.push(checkin);
    const upload = await call("/v1/checkins", {
      method: "POST", token: alice.token,
      body: { checkins: [{ id: checkin, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), type_icao: null, registration: "D-PHTO" }] },
    });
    assert.equal(upload.body.results[0].status, "stored");
  });
  after(async () => {
    for (const id of checkinsToClean) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service("aircraft?registration=eq.D-PHTO", { method: "DELETE" });
  });

  test("stores a photo, reads its size, and a repeat is stored again", async () => {
    const photo = randomUUID();
    const first = await put(alice, checkin, photo, jpeg(JFIF, ICC, SOF));
    assert.equal(first.status, 200, JSON.stringify(first.body));
    assertMatches("PhotoUploadResult", first.body);
    assert.deepEqual(first.body, { id: photo, status: "stored" });
    const [row] = await service(`checkin_photos?id=eq.${photo}&select=*`);
    assert.equal(row.checkin_id, checkin);
    assert.equal(row.width, 800);
    assert.equal(row.height, 600);
    assert.equal(row.storage_path, `${alice.id}/${checkin}/${photo}.jpg`);
    assert.equal((await put(alice, checkin, photo, jpeg(JFIF, SOF))).status, 200);
    assert.equal((await service(`checkin_photos?checkin_id=eq.${checkin}&select=id`)).length, 1);
  });

  test("refuses photos that still carry metadata, are not JPEGs, or are too large", async () => {
    const exif = await put(alice, checkin, randomUUID(), jpeg(JFIF, EXIF, SOF));
    assert.equal(exif.status, 400);
    assert.equal(exif.body.code, "invalid_request");
    const png = await put(alice, checkin, randomUUID(), Buffer.from("not a jpeg"));
    assert.equal(png.status, 415);
    const wrongType = await put(alice, checkin, randomUUID(), jpeg(JFIF, SOF), "image/png");
    assert.equal(wrongType.status, 415);
    const big = await put(alice, checkin, randomUUID(), Buffer.concat([jpeg(JFIF, SOF), Buffer.alloc(3 * 1024 * 1024)]));
    assert.equal(big.status, 413);
    assert.equal(big.body.code, "photo_too_large");
  });

  test("needs a signed-in owner and an uploaded check-in", async () => {
    assert.equal((await put(null, checkin, randomUUID(), jpeg(JFIF, SOF))).status, 401);
    const notOurs = await put(bob, checkin, randomUUID(), jpeg(JFIF, SOF));
    assert.equal(notOurs.status, 404);
    assert.equal(notOurs.body.code, "unknown_checkin");
    assert.equal((await put(alice, randomUUID(), randomUUID(), jpeg(JFIF, SOF))).status, 404);
    assert.equal((await put(alice, "nope", "nope", jpeg(JFIF, SOF))).status, 400);
  });

  test("allows four photos per check-in", async () => {
    const other = randomUUID();
    checkinsToClean.push(other);
    await call("/v1/checkins", {
      method: "POST", token: alice.token,
      body: { checkins: [{ id: other, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration: "D-PHTO" }] },
    });
    for (let i = 0; i < 4; i++) assert.equal((await put(alice, other, randomUUID(), jpeg(JFIF, SOF))).status, 200);
    const fifth = await put(alice, other, randomUUID(), jpeg(JFIF, SOF));
    assert.equal(fifth.status, 409);
    assert.equal(fifth.body.code, "too_many_photos");
  });

  const remove = async (user, checkinId, photoId) => {
    const response = await fetch(`${API}/functions/v1/checkins/${checkinId}/photos/${photoId}`, {
      method: "DELETE",
      headers: user ? { Authorization: `Bearer ${user.token}` } : {},
    });
    return response.status;
  };
  /** Whether the file is still in storage, read as the service role. */
  const fileExists = async (path) => {
    const response = await fetch(`${API}/storage/v1/object/photos/${path}`, {
      headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` },
    });
    await response.arrayBuffer();
    return response.status === 200;
  };

  test("deletes one photo for good: the row, the file, and the check-in stays", async () => {
    const photo = randomUUID();
    const path = `${alice.id}/${checkin}/${photo}.jpg`;
    assert.equal((await put(alice, checkin, photo, jpeg(JFIF, SOF))).status, 200);
    assert.equal(await fileExists(path), true);
    assert.equal(await remove(alice, checkin, photo), 204);
    assert.equal((await service(`checkin_photos?id=eq.${photo}&select=id`)).length, 0);
    assert.equal(await fileExists(path), false, "the file is removed from storage");
    assert.equal((await service(`checkins?id=eq.${checkin}&select=id`)).length, 1);
    // Repeating it is harmless
    assert.equal(await remove(alice, checkin, photo), 204);
  });

  test("only the owner can delete a photo, and it needs a signed-in person", async () => {
    const photo = randomUUID();
    assert.equal((await put(alice, checkin, photo, jpeg(JFIF, SOF))).status, 200);
    assert.equal(await remove(bob, checkin, photo), 204);
    assert.equal((await service(`checkin_photos?id=eq.${photo}&select=id`)).length, 1, "someone else's delete does nothing");
    assert.equal(await remove(null, checkin, photo), 401);
    assert.equal(await remove(alice, "not-a-uuid", photo), 400);
    assert.equal(await remove(alice, checkin, photo), 204);
  });

  test("the files of a deleted check-in are removed by the clean-up", async () => {
    const doomed = randomUUID();
    await call("/v1/checkins", {
      method: "POST", token: alice.token,
      body: { checkins: [{ id: doomed, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration: "D-PHTO" }] },
    });
    const photo = randomUUID();
    const path = `${alice.id}/${doomed}/${photo}.jpg`;
    assert.equal((await put(alice, doomed, photo, jpeg(JFIF, SOF))).status, 200);
    const deleted = await fetch(`${API}/rest/v1/rpc/delete_checkin`, {
      method: "POST",
      headers: { apikey: ANON_KEY, Authorization: `Bearer ${alice.token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ target: doomed }),
    });
    assert.equal(deleted.status, 204);
    // Deleting the check-in leaves the file until the clean-up runs
    assert.equal(await fileExists(path), true);
    const cleanup = await fetch(`${API}/functions/v1/checkins/cleanup-photos`, { method: "POST", headers: { Authorization: `Bearer ${alice.token}` } });
    assert.equal(cleanup.status, 204);
    assert.equal(await fileExists(path), false);
    const noToken = await fetch(`${API}/functions/v1/checkins/cleanup-photos`, { method: "POST" });
    assert.equal(noToken.status, 401);
  });
});

describe("POST /v1/checkins", () => {
  const TYPE = "ZT99";
  const AIRPORT = 900001;
  const AIRPORT_2 = 900002;
  const registrations = [];
  const ids = [];
  let alice;
  let bob;

  const registration = () => {
    const letters = Array.from({ length: 4 }, () => String.fromCharCode(65 + Math.floor(Math.random() * 26))).join("");
    registrations.push(`D-${letters}`);
    return registrations.at(-1);
  };
  const item = (overrides = {}) => {
    const id = randomUUID();
    ids.push(id);
    return { id, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration: registration(), ...overrides };
  };
  const upload = (user, checkins) => call("/v1/checkins", { method: "POST", token: user.token, body: { checkins } });
  const stored = (id) => service(`checkins?id=eq.${id}&select=*`);

  before(async () => {
    await service("aircraft_types", { method: "POST", body: { icao_code: TYPE, manufacturer: "Test", model: "Zero" } });
    await service("airports", {
      method: "POST",
      body: { id: AIRPORT, icao: "ZZZZ", name: "Test", country_code: "DE", continent: "EU", location: "POINT(8.5 50.0)" },
    });
    await service("airports", {
      method: "POST",
      body: { id: AIRPORT_2, icao: "ZZZY", name: "Test Two", country_code: "DE", continent: "EU", location: "POINT(8.5 51.0)" },
    });
    alice = await signUp();
    bob = await signUp();
  });
  after(async () => {
    for (const id of ids) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    for (const value of registrations) await service(`aircraft?registration=eq.${value}`, { method: "DELETE" });
    await service(`airports?id=eq.${AIRPORT}`, { method: "DELETE" });
    await service(`airports?id=eq.${AIRPORT_2}`, { method: "DELETE" });
    await service(`aircraft_types?icao_code=eq.${TYPE}`, { method: "DELETE" });
  });

  test("stores a batch and matches the contract", async () => {
    const first = item({ type_icao: TYPE, airport_id: AIRPORT, latitude: 50.03, longitude: 8.57 });
    const second = item();
    const response = await upload(alice, [first, second]);
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assertMatches("CheckinUploadResult", response.body);
    assert.deepEqual(response.body.results, [
      { id: first.id, status: "stored" },
      { id: second.id, status: "stored" },
    ]);

    const [row] = await stored(first.id);
    assert.equal(row.user_id, alice.id);
    assert.equal(row.kind, "spotted");
    assert.equal(row.type_icao, TYPE);
    assert.equal(row.airport_id, AIRPORT);
    assert.equal(row.visibility, "private");
    assert.equal(row.verification, "none");
    assert.ok(row.location, "the location is stored");

    // The shared aircraft row holds only the registration.
    const [aircraft] = await service(`aircraft?registration=eq.${first.registration}&select=*`);
    assert.equal(aircraft.id, row.aircraft_id);
    assert.equal(aircraft.data_status, "user_submitted");
    assert.equal(aircraft.type_icao, null);
    assert.equal(aircraft.operator_id, null);
  });

  test("uploading the same batch again stores nothing twice", async () => {
    const batch = [item(), item({ visibility: "public" })];
    const one = await upload(alice, batch);
    const two = await upload(alice, batch);
    assert.deepEqual(one.body, two.body);
    assert.deepEqual(two.body.results.map((r) => r.status), ["stored", "stored"]);
    for (const { id } of batch) assert.equal((await stored(id)).length, 1);
    assert.equal((await stored(batch[1].id))[0].visibility, "public");
  });

  test("two users sharing a registration share one aircraft row", async () => {
    const shared = registration();
    await upload(alice, [item({ registration: shared })]);
    await upload(bob, [item({ registration: shared })]);
    assert.equal((await service(`aircraft?registration=eq.${shared}&select=id`)).length, 1);
  });

  test("a type-only check-in creates no aircraft", async () => {
    const typeOnly = item({ registration: undefined, type_icao: TYPE });
    const response = await upload(alice, [typeOnly]);
    assert.equal(response.body.results[0].status, "stored");
    assert.equal((await stored(typeOnly.id))[0].aircraft_id, null);
  });

  test("an airport visit stores the airport and why the user was there, and ignores aircraft fields", async () => {
    const visit = item({ kind: "airport", airport_id: AIRPORT, context: "departing", type_icao: TYPE });
    const response = await upload(alice, [visit]);
    assert.deepEqual(response.body.results, [{ id: visit.id, status: "stored" }]);
    const [row] = await stored(visit.id);
    assert.equal(row.kind, "airport");
    assert.equal(row.airport_id, AIRPORT);
    assert.equal(row.visit_context, "departing");
    assert.equal(row.aircraft_id, null);
    assert.equal(row.type_icao, null);
    assert.equal((await upload(alice, [visit])).body.results[0].status, "stored", "a repeat is stored again");
  });

  test("a flight stores its route, details and the distance the server works out", async () => {
    const flight = item({
      kind: "flown", origin_id: AIRPORT, destination_id: AIRPORT_2, flight_number: "lh 400",
      cabin: "economy", seat: "12a", registration: undefined, type_icao: TYPE,
    });
    const response = await upload(alice, [flight]);
    assert.deepEqual(response.body.results, [{ id: flight.id, status: "stored" }]);
    const [row] = await stored(flight.id);
    assert.equal(row.kind, "flown");
    assert.equal(row.origin_id, AIRPORT);
    assert.equal(row.destination_id, AIRPORT_2);
    assert.equal(row.flight_number, "LH400");
    assert.equal(row.cabin_class, "economy");
    assert.equal(row.seat, "12A");
    assert.ok(row.distance_km >= 105 && row.distance_km <= 118, `distance ${row.distance_km}`);
    assert.equal(row.type_icao, TYPE);
  });

  test("another user's id is rejected and the original stays untouched", async () => {
    const mine = item();
    await upload(alice, [mine]);
    const response = await upload(bob, [{ ...mine, registration: registration() }]);
    assert.deepEqual(response.body.results, [{ id: mine.id, status: "rejected", code: "id_taken" }]);
    assert.equal((await stored(mine.id))[0].user_id, alice.id);
  });

  test("sending your own check-in again corrects its aircraft and flight details, nothing else", async () => {
    const flight = item({
      kind: "flown", origin_id: AIRPORT, destination_id: AIRPORT_2, registration: undefined, type_icao: undefined,
      visibility: "public",
    });
    await upload(alice, [flight]);
    const plane = registration();
    const fixed = { ...flight, registration: plane, type_icao: TYPE, flight_number: "lh400", seat: "3a",
      origin_id: AIRPORT_2, destination_id: AIRPORT, visibility: "private" };
    assert.equal((await upload(alice, [fixed])).body.results[0].status, "stored");
    const rows = await stored(flight.id);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].type_icao, TYPE);
    assert.equal(rows[0].flight_number, "LH400");
    assert.equal(rows[0].seat, "3A");
    assert.ok(rows[0].aircraft_id, "the registration is linked");
    assert.equal(rows[0].origin_id, AIRPORT, "the route stays");
    assert.equal(rows[0].visibility, "public", "the sharing stays");
  });

  test("a bad item is rejected and the rest of the batch is stored", async () => {
    const good = item();
    const cases = [
      ["unsupported_kind", item({ kind: "banana" })],
      ["missing_airport", item({ kind: "airport", registration: undefined })],
      ["missing_route", item({ kind: "flown" })],
      ["invalid_route", item({ kind: "flown", origin_id: AIRPORT, destination_id: AIRPORT })],
      ["invalid_context", item({ kind: "airport", airport_id: AIRPORT, context: "napping" })],
      ["missing_aircraft", item({ registration: undefined })],
      ["invalid_registration", item({ registration: "not a registration" })],
      ["invalid_time", item({ occurred_at: new Date(Date.now() + 3 * 86400_000).toISOString() })],
      ["invalid_request", item({ occurred_at: "banana" })],
      ["unknown_type", item({ type_icao: "NOPE" })],
      ["unknown_airport", item({ airport_id: 987654 })],
      ["invalid_request", item({ airport_id: "x" })],
      ["invalid_location", item({ latitude: 50 })],
      ["invalid_location", item({ latitude: 95, longitude: 8 })],
      ["invalid_visibility", item({ visibility: "everyone" })],
    ];
    const response = await upload(alice, [good, ...cases.map(([, bad]) => bad)]);
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assertMatches("CheckinUploadResult", response.body);
    assert.deepEqual(response.body.results[0], { id: good.id, status: "stored" });
    cases.forEach(([code, bad], index) => {
      assert.deepEqual(response.body.results[index + 1], { id: bad.id, status: "rejected", code }, `case ${index}`);
    });
    for (const [, bad] of cases) assert.equal((await stored(bad.id)).length, 0, "rejected items are not stored");
    assert.equal((await stored(good.id)).length, 1);
  });

  test("rejects a request that is not valid", async () => {
    const tooMany = Array.from({ length: 51 }, () => item());
    const bad = [
      ["empty list", { checkins: [] }],
      ["not a list", { checkins: "x" }],
      ["missing list", {}],
      ["too many", { checkins: tooMany }],
      ["item without id", { checkins: [{ kind: "spotted" }] }],
      ["item that is not an object", { checkins: ["x"] }],
    ];
    for (const [name, body] of bad) assertError(await call("/v1/checkins", { method: "POST", token: alice.token, body }), 400, name);

    const same = item();
    assertError(await call("/v1/checkins", { method: "POST", token: alice.token, body: { checkins: [same, same] } }), 400);
    assertError(await call("/v1/checkins", { method: "POST", token: alice.token, rawBody: "not json" }), 400);
    assertError(await call("/v1/checkins", { method: "POST", token: alice.token, body: [] }), 400);
  });

  test("rejects other methods and paths", async () => {
    assertError(await call("/v1/checkins", { token: alice.token }), 405);
    assertError(await call("/v1/checkins/x", { method: "POST", token: alice.token, body: {} }), 404);
  });

  test("clients still cannot write check-ins or aircraft directly", async () => {
    const direct = async (table, body) => {
      const response = await fetch(`${API}/rest/v1/${table}`, {
        method: "POST",
        headers: { apikey: ANON_KEY, Authorization: `Bearer ${alice.token}`, "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      return response.status;
    };
    const attempt = item();
    assert.ok([401, 403].includes(await direct("checkins", { id: attempt.id, user_id: alice.id, kind: "spotted", occurred_at: attempt.occurred_at })));
    assert.ok([401, 403].includes(await direct("aircraft", { registration: registration() })));
  });
});

describe("badges and progress", () => {
  const registrations = [];
  const ids = [];

  after(async () => {
    for (const id of ids) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    for (const value of registrations) await service(`aircraft?registration=eq.${value}`, { method: "DELETE" });
  });

  const spot = () => {
    const letters = Array.from({ length: 4 }, () => String.fromCharCode(65 + Math.floor(Math.random() * 26))).join("");
    registrations.push(`D-${letters}`);
    const id = randomUUID();
    ids.push(id);
    return { id, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration: registrations.at(-1) };
  };
  const upload = (user, checkins) => call("/v1/checkins", { method: "POST", token: user.token, body: { checkins } });
  const progress = (user) => call("/v1/me/progress", { token: user.token });

  test("a new user starts at level 1 with no XP, and hidden badges stay hidden", async () => {
    const user = await signUp();
    const response = await progress(user);
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assertMatches("Progress", response.body);
    assert.equal(response.body.xp, 0);
    assert.equal(response.body.level, 1);
    assert.equal(response.body.hidden_remaining, 0);
    assert.equal(response.body.badges.length, 38);
    assert.ok(response.body.badges.every((badge) => !badge.hidden && badge.level === 0));
    assert.ok(response.body.badges.every((badge) => typeof badge.name.en === "string" && typeof badge.name.de === "string"));
  });

  test("an upload reports the unlocked badge, XP and level, and the answer matches the contract", async () => {
    const user = await signUp();
    const first = spot();
    const response = await upload(user, [first]);
    assert.equal(response.status, 200, JSON.stringify(response.body));
    assertMatches("CheckinUploadResult", response.body);
    assert.deepEqual(response.body.results, [{ id: first.id, status: "stored" }]);
    assert.deepEqual(response.body.badges_unlocked.map((badge) => badge.id), ["wheels_up"]);
    assert.equal(response.body.badges_unlocked[0].name.de, "Abheben");
    assert.equal(response.body.xp, 75, "10 for the check-in, 15 for a new registration, 50 for the badge");
    assert.equal(response.body.level, 1);
  });

  test("a repeated upload unlocks nothing new, but progress still has the badge", async () => {
    const user = await signUp();
    const first = spot();
    await upload(user, [first]);
    const again = await upload(user, [first]);
    assert.deepEqual(again.body.badges_unlocked, []);

    const response = await progress(user);
    const wheelsUp = response.body.badges.find((badge) => badge.id === "wheels_up");
    assert.equal(wheelsUp.level, 1);
    assert.ok(wheelsUp.unlocked_at);
    assert.equal(response.body.xp, 75);
    assert.equal(response.body.badges.find((badge) => badge.id === "logbook").value, 1);
  });

  test("progress catches up on check-ins that were stored without the engine", async () => {
    const user = await signUp();
    const item = spot();
    // Stored directly, as the check-ins uploaded before badges existed were.
    const [aircraft] = await service("aircraft", { method: "POST", body: { registration: item.registration, data_status: "user_submitted" } });
    await service("checkins", { method: "POST", body: { id: item.id, user_id: user.id, kind: "spotted", occurred_at: item.occurred_at, aircraft_id: aircraft.id } });

    const response = await progress(user);
    assert.equal(response.body.badges.find((badge) => badge.id === "wheels_up").level, 1);
    assert.equal(response.body.xp, 75);
  });

  test("rejects other methods", async () => {
    const user = await signUp();
    assertError(await call("/v1/me/progress", { method: "POST", token: user.token, body: {} }), 405);
  });
});

describe("GET /v1/me/entitlements", () => {
  let alice, bob;
  before(async () => {
    alice = await signUp();
    bob = await signUp();
  });

  test("is empty for a new user", async () => {
    const response = await call("/v1/me/entitlements", { token: alice.token });
    assert.equal(response.status, 200);
    assertMatches("EntitlementList", response.body);
    assert.deepEqual(response.body.entitlements, []);
  });

  test("returns only the user's own entitlements, without store secrets", async () => {
    await service("entitlements", {
      method: "POST",
      body: {
        user_id: alice.id, entitlement: "pro", store: "app_store", product_id: "pro_yearly",
        original_transaction_id: "secret", status: "active", expires_at: "2030-01-01T00:00:00Z", auto_renew: true,
      },
    });

    const response = await call("/v1/me/entitlements", { token: alice.token });
    assert.equal(response.status, 200);
    assertMatches("EntitlementList", response.body);
    assert.equal(response.body.entitlements.length, 1);
    assert.equal(response.body.entitlements[0].status, "active");
    assert.ok(!JSON.stringify(response.body).includes("secret"), "must not expose the transaction ID");

    const other = await call("/v1/me/entitlements", { token: bob.token });
    assert.deepEqual(other.body.entitlements, []);
  });

  test("unknown paths return 404", async () => {
    assertError(await call("/v1/me/other", { token: alice.token }), 404);
  });
});

/** Calls a database function or table as a signed-in user, the way the apps do. */
async function rest(path, { method = "POST", token, body } = {}) {
  const response = await fetch(`${API}/rest/v1/${path}`, {
    method,
    headers: { apikey: ANON_KEY, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  return { status: response.status, body: text ? JSON.parse(text) : null };
}

describe("social: sharing, feed, reports and comments", () => {
  let alice, bob;
  const checkin = randomUUID();
  before(async () => {
    alice = await signUp();
    bob = await signUp();
    await service("follows", { method: "POST", body: { follower: bob.id, followee: alice.id } });
  });

  test("a check-in is private until the account shares, and then shows in a follower's feed", async () => {
    const upload = (id) => call("/v1/checkins", {
      method: "POST", token: alice.token,
      body: { checkins: [{ id, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration: "D-AIMA" }] },
    });
    assert.equal((await upload(checkin)).status, 200);
    let feed = await rest("rpc/get_feed", { token: bob.token, body: {} });
    assert.equal(feed.status, 200, JSON.stringify(feed.body));
    assert.equal(feed.body.length, 0, "private check-ins stay out of other people's feeds");

    const shared = await rest("rpc/set_sharing", { token: alice.token, body: { new_default: "public", apply_to_existing: true } });
    assert.equal(shared.status, 200, JSON.stringify(shared.body));
    assert.equal(shared.body, 1);

    feed = await rest("rpc/get_feed", { token: bob.token, body: {} });
    assert.equal(feed.body.length, 1);
    assert.equal(feed.body[0].id, checkin);
    assert.equal(feed.body[0].registration, "D-AIMA");
    assert.equal(feed.body[0].salutes, 0);
    assert.ok(!("location" in feed.body[0]), "no raw location");
  });

  test("the feed needs a signed-in user", async () => {
    const response = await fetch(`${API}/rest/v1/rpc/get_feed`, {
      method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: "{}",
    });
    assert.ok([401, 403].includes(response.status), `status ${response.status}`);
  });

  test("a salute is counted, and a reported check-in is stored once for the owner to review", async () => {
    const salute = await rest("salutes", { token: bob.token, body: { user_id: bob.id, checkin_id: checkin } });
    assert.equal(salute.status, 201, JSON.stringify(salute.body));
    const feed = await rest("rpc/get_feed", { token: bob.token, body: {} });
    assert.equal(feed.body[0].salutes, 1);
    assert.equal(feed.body[0].saluted, true);

    const report = await rest("rpc/report", { token: bob.token, body: { report_kind: "checkin", report_target: checkin, report_reason: "test" } });
    assert.equal(report.body, "reported");
    const rows = await service(`reports?reporter=eq.${bob.id}`);
    assert.equal(rows.length, 1);
  });

  test("a comment with a blocked word is refused", async () => {
    const response = await rest("comments", { token: bob.token, body: { checkin_id: checkin, user_id: bob.id, body: "scheisse" } });
    assert.equal(response.status, 400, JSON.stringify(response.body));
    assert.equal(response.body.code, "23514");
    const fine = await rest("comments", { token: bob.token, body: { checkin_id: checkin, user_id: bob.id, body: "Great shot!" } });
    assert.equal(fine.status, 201, JSON.stringify(fine.body));
  });

  test("comments are read with their author embedded, as every installed app does, and have salutes and mentions", async () => {
    // The mention and salute tables must not give PostgREST a second way from comments to profiles (PGRST201).
    const read = await rest(`comments?select=id,user_id,body,created_at,profiles(username,display_name)&checkin_id=eq.${checkin}&order=created_at.asc`, { method: "GET", token: bob.token });
    assert.equal(read.status, 200, JSON.stringify(read.body));
    assert.ok(read.body.length >= 1 && read.body[0].profiles.username, "the author is embedded");
    const extras = await rest("rpc/get_comment_extras", { token: bob.token, body: { p_checkin: checkin } });
    assert.equal(extras.status, 200, JSON.stringify(extras.body));
    assert.equal(extras.body.length, read.body.length);
    const salute = await rest("rpc/set_comment_salute", { token: bob.token, body: { p_comment: read.body[0].id, p_on: true } });
    assert.equal(salute.status, 204, JSON.stringify(salute.body));
    const again = await rest("rpc/get_comment_extras", { token: bob.token, body: { p_checkin: checkin } });
    assert.equal(again.body.find((row) => row.comment_id === read.body[0].id).salutes, 1);
  });
});

describe("photos for other people", () => {
  let alice, bob, stranger;
  const shared = randomUUID();
  const hidden = randomUUID();
  const photoOf = { [shared]: randomUUID(), [hidden]: randomUUID() };
  const pathOf = (id) => `${alice.id}/${id}/${photoOf[id]}.jpg`;
  const sign = (user, path) => fetch(`${API}/storage/v1/object/sign/photos/${path}`, {
    method: "POST",
    headers: { apikey: ANON_KEY, Authorization: `Bearer ${user.token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ expiresIn: 60 }),
  });

  before(async () => {
    alice = await signUp();
    bob = await signUp();
    stranger = await signUp();
    await service("follows", { method: "POST", body: { follower: bob.id, followee: alice.id } });
    for (const [id, visibility] of [[shared, "public"], [hidden, "private"]]) {
      const upload = await call("/v1/checkins", {
        method: "POST", token: alice.token,
        body: { checkins: [{ id, kind: "spotted", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), registration: "D-AIPF", visibility }] },
      });
      assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
      const response = await fetch(`${API}/functions/v1/checkins/${id}/photos/${photoOf[id]}`, {
        method: "PUT", headers: { Authorization: `Bearer ${alice.token}`, "Content-Type": "image/jpeg" }, body: jpeg(JFIF, SOF),
      });
      assert.equal(response.status, 200);
    }
  });
  after(async () => {
    for (const id of [shared, hidden]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service("aircraft?registration=eq.D-AIPF", { method: "DELETE" });
  });

  test("a viewer gets a working link for a shared photo, but not for a private one", async () => {
    const rows = await rest(`checkin_photos?select=id,storage_path&checkin_id=in.(${shared},${hidden})`, { method: "GET", token: bob.token });
    assert.deepEqual(rows.body.map((row) => row.storage_path), [pathOf(shared)]);

    const ok = await sign(bob, pathOf(shared));
    assert.equal(ok.status, 200);
    const { signedURL } = await ok.json();
    const file = await fetch(`${API}/storage/v1${signedURL}`);
    assert.equal(file.status, 200);
    assert.equal(file.headers.get("content-type"), "image/jpeg");

    assert.notEqual((await sign(bob, pathOf(hidden))).status, 200, "a private photo can't be signed for someone else");
    assert.equal((await sign(alice, pathOf(hidden))).status, 200, "the owner can");
  });

  test("a photo can be reported by someone who sees it", async () => {
    const [{ id }] = await service(`checkin_photos?checkin_id=eq.${shared}&select=id`);
    const report = await rest("rpc/report", { token: stranger.token, body: { report_kind: "photo", report_target: id, report_reason: "test" } });
    assert.equal(report.body, "reported");
    const missing = await rest("rpc/report", { token: bob.token, body: { report_kind: "photo", report_target: photoOf[hidden] } });
    assert.equal(missing.body, "unknown_target");
  });
});

/** Uploads a JPEG as a profile image into the folder of [folderOwnerId], acting as [user]. */
function putAvatar(user, folderOwnerId, { body = jpeg(JFIF, SOF), type = "image/jpeg" } = {}) {
  return fetch(`${API}/storage/v1/object/avatars/${folderOwnerId}/avatar.jpg`, {
    method: "POST", headers: { apikey: ANON_KEY, Authorization: `Bearer ${user.token}`, "Content-Type": type, "x-upsert": "true" }, body,
  });
}

describe("profile images", () => {
  let alice, bob;
  before(async () => {
    alice = await signUp();
    bob = await signUp();
  });
  after(async () => {
    for (const user of [alice, bob]) {
      await fetch(`${API}/auth/v1/admin/users/${user.id}`, { method: "DELETE", headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` } });
    }
  });

  test("you can set and replace your own image, and anyone can read it", async () => {
    assert.equal((await putAvatar(alice, alice.id)).status, 200);
    assert.equal((await putAvatar(alice, alice.id)).status, 200, "replacing works");
    const read = await fetch(`${API}/storage/v1/object/public/avatars/${alice.id}/avatar.jpg`);
    assert.equal(read.status, 200, "no sign-in is needed to read it");
    assert.equal(read.headers.get("content-type"), "image/jpeg");
  });

  test("you cannot write into someone else's folder", async () => {
    const response = await putAvatar(bob, alice.id);
    assert.ok(response.status === 400 || response.status === 403, `refused, got ${response.status}`);
  });

  test("only JPEG files are accepted", async () => {
    const response = await putAvatar(alice, alice.id, { body: Buffer.from("not an image"), type: "text/plain" });
    assert.ok(response.status >= 400, `refused, got ${response.status}`);
  });

  test("a file over 512 KB is refused", async () => {
    const response = await putAvatar(alice, alice.id, { body: Buffer.alloc(600 * 1024, 1) });
    assert.ok(response.status >= 400, `refused, got ${response.status}`);
  });

  test("you can remove your own image", async () => {
    const response = await fetch(`${API}/storage/v1/object/avatars/${alice.id}/avatar.jpg`, {
      method: "DELETE", headers: { apikey: ANON_KEY, Authorization: `Bearer ${alice.token}` },
    });
    assert.equal(response.status, 200);
    assert.equal((await fetch(`${API}/storage/v1/object/public/avatars/${alice.id}/avatar.jpg`)).status, 400);
  });
});

describe("DELETE /v1/me", () => {
  let alice, bob;
  const checkin = randomUUID();
  const photo = randomUUID();
  const kept = randomUUID();
  const del = (user) => fetch(`${API}/functions/v1/me`, { method: "DELETE", headers: user ? { Authorization: `Bearer ${user.token}` } : {} });

  before(async () => {
    alice = await signUp();
    bob = await signUp();
    const upload = (user, id) => call("/v1/checkins", {
      method: "POST", token: user.token,
      body: { checkins: [{ id, kind: "spotted", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), registration: "D-AIDL", visibility: "public" }] },
    });
    assert.equal((await upload(alice, checkin)).body.results[0].status, "stored");
    assert.equal((await upload(bob, kept)).body.results[0].status, "stored");
    const put = await fetch(`${API}/functions/v1/checkins/${checkin}/photos/${photo}`, {
      method: "PUT", headers: { Authorization: `Bearer ${alice.token}`, "Content-Type": "image/jpeg" }, body: jpeg(JFIF, SOF),
    });
    assert.equal(put.status, 200);
    const avatar = await putAvatar(alice, alice.id);
    assert.equal(avatar.status, 200, "the avatar upload works");
    await service("follows", { method: "POST", body: { follower: bob.id, followee: alice.id } });
    await rest("comments", { token: bob.token, body: { checkin_id: checkin, user_id: bob.id, body: "Nice" } });
    await rest("comments", { token: alice.token, body: { checkin_id: kept, user_id: alice.id, body: "Thanks" } });
  });
  after(async () => {
    await service(`checkins?id=eq.${kept}`, { method: "DELETE" });
    await service("aircraft?registration=eq.D-AIDL", { method: "DELETE" });
    await fetch(`${API}/auth/v1/admin/users/${bob.id}`, { method: "DELETE", headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` } });
  });

  test("needs a signed-in user, and refuses other methods", async () => {
    assert.equal((await del(null)).status, 401);
    const get = await fetch(`${API}/functions/v1/me`, { headers: { Authorization: `Bearer ${alice.token}` } });
    assert.equal(get.status, 405);
    assert.equal((await service(`profiles?id=eq.${alice.id}&select=id`)).length, 1, "nothing was deleted");
  });

  test("removes the account, its rows and its photo files, and leaves other people alone", async () => {
    const response = await del(alice);
    assert.equal(response.status, 204);

    for (const table of ["profiles?id", "checkins?user_id", "follows?followee", "comments?user_id", "blocks?blocker"]) {
      assert.equal((await service(`${table}=eq.${alice.id}&select=*`)).length, 0, `${table} is empty`);
    }
    assert.equal((await service(`checkin_photos?id=eq.${photo}&select=id`)).length, 0);
    const file = await fetch(`${API}/storage/v1/object/photos/${alice.id}/${checkin}/${photo}.jpg`, {
      headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` },
    });
    assert.equal(file.status, 400, "the photo file is gone");
    assert.equal((await fetch(`${API}/storage/v1/object/public/avatars/${alice.id}/avatar.jpg`)).status, 400, "the profile image is gone");
    const users = await fetch(`${API}/auth/v1/admin/users/${alice.id}`, { headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` } });
    assert.equal(users.status, 404, "the sign-in is gone");

    assert.equal((await service(`profiles?id=eq.${bob.id}&select=id`)).length, 1, "bob is untouched");
    assert.equal((await service(`checkins?id=eq.${kept}&select=id`)).length, 1);
    assert.equal((await service(`comments?checkin_id=eq.${checkin}&select=id`)).length, 0, "comments under the deleted check-in are gone");
    assert.equal((await service(`comments?checkin_id=eq.${kept}&select=id`)).length, 0, "alice's comment under bob's check-in is gone");
  });

  test("the old access token no longer works", async () => {
    assert.equal((await del(alice)).status, 401);
  });
});

describe("data export", () => {
  let alice, bob;
  const mine = randomUUID();
  const theirs = randomUUID();
  before(async () => {
    alice = await signUp();
    bob = await signUp();
    const upload = (user, id, registration) => call("/v1/checkins", {
      method: "POST", token: user.token,
      body: { checkins: [{ id, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration, note: `note-${registration}` }] },
    });
    assert.equal((await upload(alice, mine, "D-AIXA")).body.results[0].status, "stored");
    assert.equal((await upload(bob, theirs, "D-AIXB")).body.results[0].status, "stored");
  });
  after(async () => {
    for (const id of [mine, theirs]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service("aircraft?registration=in.(D-AIXA,D-AIXB)", { method: "DELETE" });
  });

  test("returns the caller's data and nobody else's", async () => {
    const response = await rest("rpc/export_my_data", { token: alice.token, body: {} });
    assert.equal(response.status, 200, JSON.stringify(response.body));
    const doc = response.body;
    assert.equal(doc.profile.id, alice.id);
    assert.deepEqual(doc.checkins.map((c) => c.id), [mine]);
    assert.equal(doc.checkins[0].registration, "D-AIXA");
    for (const key of ["photos", "comments_written", "salutes_given", "following", "followers", "blocked", "badges", "devices"]) {
      assert.ok(Array.isArray(doc[key]), `${key} is a list`);
    }
    assert.ok(!JSON.stringify(doc).includes("D-AIXB"), "nothing of bob's");
  });

  test("needs a signed-in user", async () => {
    const response = await fetch(`${API}/rest/v1/rpc/export_my_data`, {
      method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: "{}",
    });
    assert.ok([401, 403].includes(response.status), `status ${response.status}`);
  });
});

describe("a person's check-ins", () => {
  let alice, bob;
  const shared = randomUUID();
  const hidden = randomUUID();
  before(async () => {
    alice = await signUp();
    bob = await signUp();
    for (const [id, visibility] of [[shared, "public"], [hidden, "private"]]) {
      const upload = await call("/v1/checkins", {
        method: "POST", token: alice.token,
        body: { checkins: [{ id, kind: "spotted", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), registration: "D-AIPP", visibility }] },
      });
      assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
    }
  });
  after(async () => {
    for (const id of [shared, hidden]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service("aircraft?registration=eq.D-AIPP", { method: "DELETE" });
  });

  test("a stranger gets the shared check-in only, and the owner gets both", async () => {
    const seen = await rest("rpc/get_person_checkins", { token: bob.token, body: { target: alice.id } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.deepEqual(seen.body.map((c) => c.id), [shared]);
    assert.equal(seen.body[0].username.length > 0, true);
    const own = await rest("rpc/get_person_checkins", { token: alice.token, body: { target: alice.id } });
    assert.deepEqual(own.body.map((c) => c.id).sort(), [shared, hidden].sort());
  });

  test("one check-in by id: a stranger gets the shared one, a hidden one looks like it doesn't exist", async () => {
    const seen = await rest("rpc/get_checkin", { token: bob.token, body: { target: shared } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.deepEqual(seen.body.map((c) => c.id), [shared]);
    assert.equal(seen.body[0].cabin, null, "cabin and seat are private");
    assert.deepEqual((await rest("rpc/get_checkin", { token: bob.token, body: { target: hidden } })).body, []);
    assert.deepEqual((await rest("rpc/get_checkin", { token: bob.token, body: { target: randomUUID() } })).body, []);
    assert.deepEqual((await rest("rpc/get_checkin", { token: alice.token, body: { target: hidden } })).body.map((c) => c.id), [hidden]);
  });

  test("you can delete your own check-in, nobody else's, and deleting twice does nothing", async () => {
    const extra = randomUUID();
    const upload = await call("/v1/checkins", {
      method: "POST", token: alice.token,
      body: { checkins: [{ id: extra, kind: "spotted", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), registration: "D-AIPP", visibility: "public" }] },
    });
    assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
    const byBob = await rest("rpc/delete_checkin", { token: bob.token, body: { target: extra } });
    assert.equal(byBob.status, 204, JSON.stringify(byBob.body));
    assert.deepEqual((await rest("rpc/get_checkin", { token: alice.token, body: { target: extra } })).body.map((c) => c.id), [extra]);
    for (let i = 0; i < 2; i++) {
      const byAlice = await rest("rpc/delete_checkin", { token: alice.token, body: { target: extra } });
      assert.equal(byAlice.status, 204, JSON.stringify(byAlice.body));
    }
    assert.deepEqual((await rest("rpc/get_checkin", { token: alice.token, body: { target: extra } })).body, []);
  });

  test("needs a signed-in user", async () => {
    const response = await fetch(`${API}/rest/v1/rpc/get_person_checkins`, {
      method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: JSON.stringify({ target: alice.id }),
    });
    assert.ok([401, 403].includes(response.status), `status ${response.status}`);
  });
});

describe("a friend's flights for the atlas", () => {
  const FROM = 998871, TO = 998872;
  let alice, bob;
  const shared = randomUUID();
  const hidden = randomUUID();
  before(async () => {
    for (const [id, icao] of [[FROM, "ZZZF"], [TO, "ZZZG"]]) {
      await service("airports", {
        method: "POST", body: { id, icao, name: "Friend Flights Test", country_code: "DE", continent: "EU", location: "POINT(8.7 50.1)" },
      });
    }
    alice = await signUp();
    bob = await signUp();
    // Written directly: the point here is who may see a flight, not the upload.
    for (const [id, visibility] of [[shared, "public"], [hidden, "private"]]) {
      await service("checkins", {
        method: "POST",
        body: { id, user_id: alice.id, kind: "flown", occurred_at: new Date(Date.now() - 3 * 86400_000).toISOString(), origin_id: FROM, destination_id: TO, visibility },
      });
    }
  });
  after(async () => {
    for (const id of [shared, hidden]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service(`airports?id=in.(${FROM},${TO})`, { method: "DELETE" });
  });

  test("a stranger gets the shared flight only, as date and airports", async () => {
    const seen = await rest("rpc/get_friend_flights", { token: bob.token, body: { p_target: alice.id } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.equal(seen.body.length, 1);
    assert.deepEqual(Object.keys(seen.body[0]).sort(), ["destination_id", "occurred_at", "origin_id"]);
    assert.equal(seen.body[0].origin_id, FROM);
    assert.equal(seen.body[0].destination_id, TO);
  });

  test("your own flights and unknown people give nothing", async () => {
    assert.deepEqual((await rest("rpc/get_friend_flights", { token: alice.token, body: { p_target: alice.id } })).body, []);
    assert.deepEqual((await rest("rpc/get_friend_flights", { token: bob.token, body: { p_target: randomUUID() } })).body, []);
  });

  test("needs a signed-in user", async () => {
    const response = await fetch(`${API}/rest/v1/rpc/get_friend_flights`, {
      method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: JSON.stringify({ p_target: alice.id }),
    });
    assert.ok([401, 403].includes(response.status), `status ${response.status}`);
  });
});

describe("an airport's activity", () => {
  const AIRPORT_ID = 998877;
  let alice, bob;
  const shared = randomUUID();
  const hidden = randomUUID();
  before(async () => {
    await service("airports", {
      method: "POST",
      body: { id: AIRPORT_ID, icao: "ZZZX", name: "Activity Test", country_code: "DE", continent: "EU", location: "POINT(8.7 50.1)" },
    });
    alice = await signUp();
    bob = await signUp();
    for (const [id, visibility] of [[shared, "public"], [hidden, "private"]]) {
      const upload = await call("/v1/checkins", {
        method: "POST", token: alice.token,
        body: { checkins: [{ id, kind: "airport", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), airport_id: AIRPORT_ID, visibility }] },
      });
      assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
    }
  });
  after(async () => {
    for (const id of [shared, hidden]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service(`airports?id=eq.${AIRPORT_ID}`, { method: "DELETE" });
  });

  test("a stranger sees the shared visit, the owner sees both", async () => {
    const seen = await rest("rpc/get_airport_checkins", { token: bob.token, body: { airport: AIRPORT_ID } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.deepEqual(seen.body.map((c) => c.id), [shared]);
    assert.equal(seen.body[0].airport_id, AIRPORT_ID);
    const own = await rest("rpc/get_airport_checkins", { token: alice.token, body: { airport: AIRPORT_ID } });
    assert.deepEqual(own.body.map((c) => c.id).sort(), [shared, hidden].sort());
  });

  test("the counts follow the same rules", async () => {
    const seen = await rest("rpc/get_airport_activity", { token: bob.token, body: { airport: AIRPORT_ID } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.equal(seen.body[0].checkins_30d, 1);
    assert.equal(seen.body[0].top_spotters.length, 1);
    const own = await rest("rpc/get_airport_activity", { token: alice.token, body: { airport: AIRPORT_ID } });
    assert.equal(own.body[0].checkins_30d, 2);
  });

  test("need a signed-in user", async () => {
    for (const name of ["get_airport_checkins", "get_airport_activity"]) {
      const response = await fetch(`${API}/rest/v1/rpc/${name}`, {
        method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: JSON.stringify({ airport: AIRPORT_ID }),
      });
      assert.ok([401, 403].includes(response.status), `${name}: status ${response.status}`);
    }
  });
});

describe("busy airports", () => {
  const AIRPORT_ID = 998866;
  let alice, bob;
  const shared = randomUUID();
  const hidden = randomUUID();
  before(async () => {
    await service("airports", {
      method: "POST",
      body: { id: AIRPORT_ID, icao: "ZZZW", iata: "ZZW", name: "Busy Test", country_code: "DE", continent: "EU", location: "POINT(8.8 50.2)" },
    });
    alice = await signUp();
    bob = await signUp();
    for (const [id, visibility] of [[shared, "public"], [hidden, "private"]]) {
      const upload = await call("/v1/checkins", {
        method: "POST", token: alice.token,
        body: { checkins: [{ id, kind: "airport", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), airport_id: AIRPORT_ID, visibility }] },
      });
      assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
    }
  });
  after(async () => {
    for (const id of [shared, hidden]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service(`airports?id=eq.${AIRPORT_ID}`, { method: "DELETE" });
  });

  test("counts follow the same rules for a stranger and for the owner", async () => {
    const seen = await rest("rpc/get_active_airports", { token: bob.token, body: { days: 7, max_results: 30 } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    const row = seen.body.find((r) => r.airport_id === AIRPORT_ID);
    assert.equal(row.checkins, 1);
    assert.equal(row.people, 1);
    assert.equal(row.airport_code, "ZZW");
    const own = await rest("rpc/get_active_airports", { token: alice.token, body: { days: 7, max_results: 30 } });
    assert.equal(own.body.find((r) => r.airport_id === AIRPORT_ID).checkins, 2);
  });

  test("needs a signed-in user", async () => {
    const response = await fetch(`${API}/rest/v1/rpc/get_active_airports`, {
      method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: "{}",
    });
    assert.ok([401, 403].includes(response.status), `status ${response.status}`);
  });
});

describe("an aircraft type's activity", () => {
  const TYPE_CODE = "ZQXT";
  let alice, bob;
  const shared = randomUUID();
  const hidden = randomUUID();
  before(async () => {
    await service("aircraft_types", { method: "POST", body: { icao_code: TYPE_CODE, manufacturer: "Test", model: "Typepage" } });
    alice = await signUp();
    bob = await signUp();
    for (const [id, visibility] of [[shared, "public"], [hidden, "private"]]) {
      const upload = await call("/v1/checkins", {
        method: "POST", token: alice.token,
        body: { checkins: [{ id, kind: "spotted", occurred_at: new Date(Date.now() - 3 * 3600_000).toISOString(), type_icao: TYPE_CODE, visibility }] },
      });
      assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
    }
  });
  after(async () => {
    for (const id of [shared, hidden]) await service(`checkins?id=eq.${id}`, { method: "DELETE" });
    await service(`aircraft_types?icao_code=eq.${TYPE_CODE}`, { method: "DELETE" });
  });

  test("a stranger sees the shared check-in, the owner sees both", async () => {
    const seen = await rest("rpc/get_type_checkins", { token: bob.token, body: { type_code: TYPE_CODE } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.deepEqual(seen.body.map((c) => c.id), [shared]);
    assert.equal(seen.body[0].type_name, "Test Typepage");
    const own = await rest("rpc/get_type_checkins", { token: alice.token, body: { type_code: TYPE_CODE } });
    assert.deepEqual(own.body.map((c) => c.id).sort(), [shared, hidden].sort());
  });

  test("the counts follow the same rules", async () => {
    const seen = await rest("rpc/get_type_activity", { token: bob.token, body: { type_code: TYPE_CODE } });
    assert.equal(seen.status, 200, JSON.stringify(seen.body));
    assert.equal(seen.body[0].checkins_30d, 1);
    assert.equal(seen.body[0].top_spotters.length, 1);
    const own = await rest("rpc/get_type_activity", { token: alice.token, body: { type_code: TYPE_CODE } });
    assert.equal(own.body[0].checkins_30d, 2);
  });

  test("need a signed-in user", async () => {
    for (const name of ["get_type_checkins", "get_type_activity"]) {
      const response = await fetch(`${API}/rest/v1/rpc/${name}`, {
        method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: JSON.stringify({ type_code: TYPE_CODE }),
      });
      assert.ok([401, 403].includes(response.status), `${name}: status ${response.status}`);
    }
  });
});

describe("an aircraft's check-ins by registration", () => {
  const REG = "ZQ-RGT";
  let alice, bob;
  const shared = randomUUID();
  before(async () => {
    alice = await signUp();
    bob = await signUp();
    const upload = await call("/v1/checkins", {
      method: "POST", token: alice.token,
      body: { checkins: [{ id: shared, kind: "spotted", occurred_at: new Date(Date.now() - 3600_000).toISOString(), registration: REG, visibility: "public" }] },
    });
    assert.equal(upload.body.results[0].status, "stored", JSON.stringify(upload.body));
  });
  after(async () => {
    await service(`checkins?id=eq.${shared}`, { method: "DELETE" });
    await service(`aircraft?registration=eq.${REG}`, { method: "DELETE" });
  });

  test("a stranger finds it, with or without the hyphen and in any case", async () => {
    for (const spelling of [REG, "zqrgt", "ZQ RGT"]) {
      const seen = await rest("rpc/get_registration_checkins", { token: bob.token, body: { registration: spelling } });
      assert.equal(seen.status, 200, JSON.stringify(seen.body));
      assert.deepEqual(seen.body.map((c) => c.id), [shared], spelling);
      assert.equal(seen.body[0].registration, REG);
    }
  });

  test("an unknown registration gives an empty list", async () => {
    const seen = await rest("rpc/get_registration_checkins", { token: bob.token, body: { registration: "ZQ-NONE" } });
    assert.equal(seen.status, 200);
    assert.deepEqual(seen.body, []);
  });

  test("needs a signed-in user", async () => {
    const response = await fetch(`${API}/rest/v1/rpc/get_registration_checkins`, {
      method: "POST", headers: { apikey: ANON_KEY, "Content-Type": "application/json" }, body: JSON.stringify({ registration: REG }),
    });
    assert.ok([401, 403].includes(response.status), `status ${response.status}`);
  });
});

describe("POST /v1/me/apple", () => {
  test("accepts a code, and does nothing while the server has no Apple key", async () => {
    const user = await signUp();
    const response = await call("/v1/me/apple", { method: "POST", token: user.token, body: { code: "one-time-code" } });
    assert.equal(response.status, 204, JSON.stringify(response.body));
  });

  test("needs a code", async () => {
    const user = await signUp();
    assertError(await call("/v1/me/apple", { method: "POST", token: user.token, body: {} }), 400);
    assertError(await call("/v1/me/apple", { method: "GET", token: user.token }), 405);
  });
});
