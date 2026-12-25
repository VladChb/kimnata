import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import type { AddressInfo } from "node:net";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { io, type Socket } from "socket.io-client";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

// Увесь шлях зі справжньою базою: вхід, підключення ПК, Socket.IO.
describe("доступ до Socket.IO", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let clients: Socket[];
  let emails: string[];

  async function start() {
    app = buildApp({ db, attemptsPerMinute: 20, pingIntervalMs: 200, pingTimeoutMs: 200 });
    await app.listen({ port: 0, host: "127.0.0.1" });
  }

  beforeEach(async () => {
    clients = [];
    emails = [];
    await start();
  });
  afterEach(async () => {
    for (const client of clients) client.disconnect();
    await app.close();
    await db.query("DELETE FROM users WHERE email = ANY($1)", [emails]);
  });
  after(() => db.end());

  async function post(url: string, payload: object, token?: string) {
    const headers = token ? { authorization: `Bearer ${token}` } : {};
    const reply = await app.inject({ method: "POST", url, payload, headers });
    assert.ok(reply.statusCode < 300, `${url}: ${reply.statusCode}`);
    return reply.statusCode === 204 ? undefined : reply.json();
  }

  async function addOwner(): Promise<string> {
    const email = `access-test-${randomUUID()}@example.com`;
    emails.push(email);
    return (await post("/auth/register", { email, password: "correct horse" })).token;
  }

  async function addPc(token: string, name: string): Promise<{ deviceId: string; deviceKey: string }> {
    const { code, secret } = await post("/pairing/start", { name, platform: "windows" });
    await post("/pairing/confirm", { code }, token);
    return post("/pairing/claim", { secret });
  }

  function connect(auth: object, headers: Record<string, string> = {}): Socket {
    const { port } = app.server.address() as AddressInfo;
    const client = io(`http://127.0.0.1:${port}`, {
      transports: ["websocket"],
      forceNew: true,
      reconnection: false,
      auth,
      extraHeaders: headers,
    });
    clients.push(client);
    return client;
  }

  async function receive(client: Socket, event: string) {
    const [data] = await once(client as unknown as NodeJS.EventEmitter, event, {
      signal: AbortSignal.timeout(2000),
    });
    return data;
  }

  interface ListedDevice {
    name: string;
    online: boolean;
  }

  // Чекає на потрібний список. Перед ним може прийти проміжний:
  // час підключення ПК записується в базу у фоні.
  function receiveDevices(controller: Socket, isExpected: (devices: ListedDevice[]) => boolean) {
    return new Promise<ListedDevice[]>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("потрібний список не надійшов")), 2000);
      controller.on("device:status", ({ devices }: { devices: ListedDevice[] }) => {
        if (!isExpected(devices)) return;
        clearTimeout(timer);
        resolve(devices);
      });
    });
  }

  async function assertRejected(auth: object) {
    const client = connect(auth);
    assert.equal((await receive(client, "connect_error")).message, "unauthorized");
    assert.equal(client.connected, false);
  }

  test("без правильного токена або ключа підключитися не можна", async () => {
    const token = await addOwner();
    const { deviceKey } = await addPc(token, "Laptop");
    const badData = [
      {},
      { token: "wrong" },
      { deviceKey: "wrong" },
      // Токен і ключ не можна поміняти місцями.
      { token: deviceKey },
      { deviceKey: token },
      { token, deviceKey },
      // Стара версія застосунку сама називала свою роль.
      { role: "controller", name: "Пульт" },
    ];
    for (const auth of badData) await assertRejected(auth);
  });

  test("назву ПК бере з бази, а чужий власник його не бачить", async () => {
    const owner = await addOwner();
    const { deviceId, deviceKey } = await addPc(owner, "Laptop");
    await receive(connect({ deviceKey }), "connect");

    const controller = connect({ token: owner });
    const { devices } = await receive(controller, "device:status");
    assert.equal(devices.length, 1);
    assert.equal(devices[0].deviceId, deviceId);
    assert.equal(devices[0].name, "Laptop");
    assert.equal(devices[0].online, true);

    const stranger = connect({ token: await addOwner() });
    assert.deepEqual(await receive(stranger, "device:status"), { devices: [] });
    const action = { type: "slides", command: "next" };
    const command = { commandId: randomUUID(), deviceId, action };
    const reply = await stranger.timeout(2000).emitWithAck("command:execute", command);
    assert.deepEqual(reply, { ok: false, error: "device_offline" });
  });

  test("вихід закриває з'єднання пульта, а токен більше не діє", async () => {
    const token = await addOwner();
    const controller = connect({ token });
    await receive(controller, "connect");
    const closed = receive(controller, "disconnect");
    await post("/auth/logout", {}, token);
    assert.equal(await closed, "io server disconnect");
    await assertRejected({ token });
  });

  test("прострочений токен і ключ видаленого ПК не діють", async () => {
    const token = await addOwner();
    const { deviceId, deviceKey } = await addPc(token, "Laptop");
    await db.query("DELETE FROM devices WHERE id = $1", [deviceId]);
    await assertRejected({ deviceKey });
    await db.query(
      `UPDATE auth_tokens SET expires_at = now() - interval '1 minute'
       WHERE user_id = (SELECT id FROM users WHERE email = $1)`,
      [emails[0]],
    );
    await assertRejected({ token });
  });

  test("після перезапуску сервера новий код не потрібен", async () => {
    const token = await addOwner();
    const { deviceId, deviceKey } = await addPc(token, "Laptop");
    await app.close();
    await start();
    await receive(connect({ deviceKey }), "connect");
    const { devices } = await receive(connect({ token }), "device:status");
    assert.equal(devices[0].deviceId, deviceId);
    assert.equal(devices[0].online, true);
  });

  test("якщо мережа зникла без попередження, ПК стає офлайн, а час зберігається в базі", async () => {
    const token = await addOwner();
    const { deviceId, deviceKey } = await addPc(token, "Laptop");
    const controller = connect({ token });
    const before = await receive(controller, "device:status");
    assert.deepEqual(before.devices[0], { deviceId, name: "Laptop", platform: "windows", online: false, lastSeenAt: null, sound: null, items: [] });

    // Такий «ПК» підключається, але не відповідає на перевірки зв'язку сервера,
    // як комп'ютер, від якого від'єднали мережу.
    const { port } = app.server.address() as AddressInfo;
    const silentPc = new WebSocket(`ws://127.0.0.1:${port}/socket.io/?EIO=4&transport=websocket`);
    const online = receive(controller, "device:status");
    await once(silentPc, "open");
    silentPc.send(`40${JSON.stringify({ deviceKey })}`);
    assert.equal((await online).devices[0].online, true);

    const { devices } = await receive(controller, "device:status");
    assert.equal(devices[0].online, false);
    const row = await db.query("SELECT last_seen_at FROM devices WHERE id = $1", [deviceId]);
    assert.equal(devices[0].lastSeenAt, row.rows[0].last_seen_at.toISOString());
  });

  function change(method: "PATCH" | "DELETE", deviceId: string, token: string, payload?: object) {
    const headers = { authorization: `Bearer ${token}` };
    return app.inject({ method, url: `/devices/${deviceId}`, headers, ...(payload && { payload }) });
  }

  test("нову назву одразу бачать пульт і сам ПК", async () => {
    const token = await addOwner();
    const { deviceId, deviceKey } = await addPc(token, "Laptop");
    const pc = connect({ deviceKey });
    assert.equal((await receive(pc, "device:info")).name, "Laptop");
    const controller = connect({ token });
    await receive(controller, "device:status");

    const info = receive(pc, "device:info");
    const status = receiveDevices(controller, ([device]) => device?.name === "Домашній ПК");
    const reply = await change("PATCH", deviceId, token, { name: "  Домашній ПК " });
    assert.deepEqual(reply.json(), { id: deviceId, name: "Домашній ПК" });
    assert.equal((await info).name, "Домашній ПК");
    assert.equal((await status)[0]?.online, true);
  });

  test("видалений ПК від'єднується, зникає зі списку, а його ключ не діє", async () => {
    const token = await addOwner();
    const { deviceId, deviceKey } = await addPc(token, "Laptop");
    const pc = connect({ deviceKey });
    await receive(pc, "connect");
    const controller = connect({ token });
    await receive(controller, "device:status");

    const removed = receive(pc, "device:removed");
    const closed = receive(pc, "disconnect");
    const status = receiveDevices(controller, (devices) => devices.length === 0);
    assert.equal((await change("DELETE", deviceId, token)).statusCode, 204);
    await removed;
    assert.equal(await closed, "io server disconnect");
    await status;
    await assertRejected({ deviceKey });
    assert.equal((await change("DELETE", deviceId, token)).statusCode, 404);
  });

  test("чужий пристрій не можна ні перейменувати, ні видалити", async () => {
    const { deviceId, deviceKey } = await addPc(await addOwner(), "Laptop");
    const stranger = await addOwner();
    for (const reply of [
      await change("PATCH", deviceId, stranger, { name: "Мій" }),
      await change("DELETE", deviceId, stranger),
    ]) {
      assert.equal(reply.statusCode, 404);
      assert.deepEqual(reply.json(), { error: "device_not_found" });
    }
    assert.equal((await change("DELETE", deviceId, "wrong")).statusCode, 401);
    // Ключ діє, а назва не змінилася.
    assert.equal((await receive(connect({ deviceKey }), "device:info")).name, "Laptop");
  });

  test("неправильна назва або номер пристрою відхиляються", async () => {
    const token = await addOwner();
    const { deviceId } = await addPc(token, "Laptop");
    for (const payload of [{}, { name: "   " }, { name: "x".repeat(51) }, { name: "Ок", userId: "1" }]) {
      assert.equal((await change("PATCH", deviceId, token, payload)).statusCode, 400);
    }
    assert.equal((await change("DELETE", "не-номер", token)).statusCode, 400);
  });

  test("з'єднання з чужого сайту (інший Origin) відхиляється навіть із токеном", async () => {
    const client = connect({ token: await addOwner() }, { Origin: "https://evil.example" });
    await receive(client, "connect_error");
    assert.equal(client.connected, false);
  });

  test("застосунок у браузері з нашого сервера працює як пульт, але без токена ні", async () => {
    const { port } = app.server.address() as AddressInfo;
    const ourPage = { Origin: `http://127.0.0.1:${port}` };
    const token = await addOwner();
    await addPc(token, "Laptop");
    const remote = connect({ token }, ourPage);
    assert.equal((await receive(remote, "device:status")).devices.length, 1);

    const anonymous = connect({}, ourPage);
    assert.equal((await receive(anonymous, "connect_error")).message, "unauthorized");
  });
});
