import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";
import { findDevice } from "../src/devices.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

describe("підключення пристрою", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let emails: string[];
  let deviceName: string;

  beforeEach(() => {
    app = buildApp({ db, attemptsPerMinute: 5 });
    emails = [];
    // Унікальна назва дозволяє прибрати лише рядки цього тесту.
    deviceName = `pairing-test-${randomUUID()}`.slice(0, 50);
  });
  afterEach(async () => {
    await app.close();
    await db.query("DELETE FROM users WHERE email = ANY($1)", [emails]);
    await db.query("DELETE FROM pairing_requests WHERE name = $1", [deviceName]);
  });
  after(() => db.end());

  function post(url: string, body: object, token?: string) {
    const headers = token ? { authorization: `Bearer ${token}` } : {};
    return app.inject({ method: "POST", url, payload: body, headers });
  }

  async function addOwner(): Promise<string> {
    const email = `pairing-test-${randomUUID()}@example.com`;
    emails.push(email);
    const reply = await post("/auth/register", { email, password: "correct horse" });
    assert.equal(reply.statusCode, 201);
    return reply.json().token;
  }

  async function start() {
    const reply = await post("/pairing/start", { name: deviceName, platform: "windows" });
    assert.equal(reply.statusCode, 201);
    return reply.json() as { code: string; secret: string; expiresAt: string };
  }

  async function listDevices(token: string) {
    const reply = await app.inject({ url: "/devices", headers: { authorization: `Bearer ${token}` } });
    return reply.json().devices as { id: string; name: string }[];
  }

  test("повний шлях: код, підтвердження, ключ", async () => {
    const owner = await addOwner();
    const { code, secret } = await start();
    assert.match(code, /^[A-HJKMNP-Z2-9]{8}$/);

    const waiting = await post("/pairing/claim", { secret });
    assert.equal(waiting.statusCode, 202);
    assert.deepEqual(waiting.json(), { status: "pending" });

    // Код можна ввести малими літерами й через дефіс.
    const typed = `${code.slice(0, 4)}-${code.slice(4)}`.toLowerCase();
    const found = await post("/pairing/lookup", { code: typed }, owner);
    assert.deepEqual(found.json(), { name: deviceName, platform: "windows" });
    assert.equal((await post("/pairing/confirm", { code: typed }, owner)).statusCode, 200);

    const claimed = await post("/pairing/claim", { secret });
    assert.equal(claimed.statusCode, 200);
    const { deviceId, deviceKey } = claimed.json();
    assert.equal((await findDevice(db, deviceKey))?.id, deviceId);
    assert.equal(await findDevice(db, "вигаданий ключ"), undefined);
    assert.deepEqual((await listDevices(owner)).map((device) => device.id), [deviceId]);

    const { rows } = await db.query("SELECT * FROM devices WHERE id = $1", [deviceId]);
    assert.ok(!JSON.stringify(rows).includes(deviceKey));
  });

  test("код і ключ можна використати лише один раз", async () => {
    const owner = await addOwner();
    const other = await addOwner();
    const { code, secret } = await start();
    await post("/pairing/confirm", { code }, owner);
    assert.equal((await post("/pairing/confirm", { code }, other)).statusCode, 404);
    assert.equal((await post("/pairing/lookup", { code }, other)).statusCode, 404);

    const replies = await Promise.all([
      post("/pairing/claim", { secret }),
      post("/pairing/claim", { secret }),
    ]);
    assert.equal(replies.filter((reply) => reply.statusCode === 200).length, 1);
    assert.equal((await post("/pairing/claim", { secret })).statusCode, 404);
    assert.equal((await listDevices(owner)).length, 1);
  });

  test("прострочений код не діє ні до, ні після підтвердження", async () => {
    const owner = await addOwner();
    const expire = () =>
      db.query("UPDATE pairing_requests SET expires_at = now() WHERE name = $1", [deviceName]);

    const first = await start();
    await expire();
    assert.equal((await post("/pairing/lookup", { code: first.code }, owner)).statusCode, 404);
    assert.equal((await post("/pairing/confirm", { code: first.code }, owner)).statusCode, 404);

    const second = await start();
    await post("/pairing/confirm", { code: second.code }, owner);
    await expire();
    assert.equal((await post("/pairing/claim", { secret: second.secret })).statusCode, 404);
    assert.deepEqual(await listDevices(owner), []);
  });

  test("без входу не можна ні переглянути, ні підтвердити, ні побачити список", async () => {
    const { code, secret } = await start();
    assert.equal((await post("/pairing/lookup", { code })).statusCode, 401);
    assert.equal((await post("/pairing/confirm", { code })).statusCode, 401);
    assert.equal((await app.inject({ url: "/devices" })).statusCode, 401);
    assert.equal((await post("/pairing/claim", { secret })).statusCode, 202);
  });

  test("сам код не дає ключа", async () => {
    const owner = await addOwner();
    const { code } = await start();
    await post("/pairing/confirm", { code }, owner);
    assert.equal((await post("/pairing/claim", { secret: code })).statusCode, 404);
  });

  test("власник не бачить чужих пристроїв", async () => {
    const owner = await addOwner();
    const other = await addOwner();
    const { code, secret } = await start();
    await post("/pairing/confirm", { code }, owner);
    await post("/pairing/claim", { secret });
    assert.equal((await listDevices(owner)).length, 1);
    assert.deepEqual(await listDevices(other), []);
  });

  test("неправильні дані відхиляються, а підбір коду блокується", async () => {
    assert.equal((await post("/pairing/start", { name: "ПК", platform: "ios" })).statusCode, 400);
    assert.equal((await post("/pairing/start", { name: " ", platform: "web" })).statusCode, 400);

    const owner = await addOwner();
    assert.equal((await post("/pairing/confirm", { code: "0000-0000" }, owner)).statusCode, 400);
    for (let i = 0; i < 4; i++) {
      assert.equal((await post("/pairing/confirm", { code: "AAAA-AAAA" }, owner)).statusCode, 404);
    }
    const blocked = await post("/pairing/confirm", { code: "AAAA-AAAA" }, owner);
    assert.equal(blocked.statusCode, 429);
    assert.deepEqual(blocked.json(), { error: "too_many_attempts" });
  });
});
