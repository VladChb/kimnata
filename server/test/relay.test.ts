import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { afterEach, beforeEach, test } from "node:test";
import type { LaunchItem, Sound } from "@kimnata/shared";
import { io, type Socket } from "socket.io-client";
import { ids, SEEN_AT, startRelay } from "./helpers/relay-server.ts";

const TIMEOUT_MS = 200;
const next = { type: "slides", command: "next" };

let relay: Awaited<ReturnType<typeof startRelay>>;
let clients: Socket[];

beforeEach(async () => {
  clients = [];
  relay = await startRelay(0, TIMEOUT_MS);
});

afterEach(async () => {
  for (const client of clients) client.disconnect();
  await relay.close();
});

function status(deviceId: string, name: string, online: boolean, sound: Sound | null = null, items: LaunchItem[] = []) {
  return { deviceId, name, platform: "windows", online, lastSeenAt: SEEN_AT, sound, items };
}

function connect(auth: object): Socket {
  const client = io(`http://127.0.0.1:${relay.port}`, {
    transports: ["websocket"],
    forceNew: true,
    reconnection: false,
    auth,
  });
  clients.push(client);
  return client;
}

function send(client: Socket, event: string, data: unknown) {
  return client.timeout(2000).emitWithAck(event, data);
}

// Чекає на подію, але не довше ніж 2 секунди.
async function receive(client: Socket, event: string) {
  const [data] = await once(client as unknown as NodeJS.EventEmitter, event, {
    signal: AbortSignal.timeout(2000),
  });
  return data;
}

async function connectPc(deviceKey: string): Promise<Socket> {
  const pc = connect({ deviceKey });
  await receive(pc, "connect");
  return pc;
}

async function connectPair() {
  const pc = await connectPc("pc-key");
  const controller = connect({ token: "owner-token" });
  const devices = await receive(controller, "device:status");
  assert.deepEqual(devices, { devices: [status(ids.pc, "ПК", true)] });
  return { pc, controller, deviceId: ids.pc };
}

test("команда доходить до ПК, а результат до пульта", async () => {
  const { pc, controller, deviceId } = await connectPair();
  const commandId = randomUUID();
  const command = receive(pc, "command:execute");
  assert.deepEqual(await send(controller, "command:execute", { commandId, deviceId, action: next }), { ok: true });
  const { expiresAt, ...received } = await command;
  assert.deepEqual(received, { commandId, action: next });
  // Команда діє стільки ж, скільки пульт чекає на відповідь.
  assert.ok(expiresAt > Date.now() && expiresAt <= Date.now() + TIMEOUT_MS);

  const result = receive(controller, "command:result");
  assert.deepEqual(await send(pc, "command:result", { commandId, ok: true }), { ok: true });
  assert.deepEqual(await result, { commandId, ok: true });
});

test("сервер відхиляє недозволені дії та не передає їх на ПК", async () => {
  const { pc, controller, deviceId } = await connectPair();
  let received = 0;
  pc.on("command:execute", () => received++);

  const badActions = [
    { type: "shell", command: "calc" },
    { type: "open_url", url: "file:///C:/Windows/System32/calc.exe" },
    { type: "open_url", url: "javascript:alert(1)" },
    { type: "open_url", url: "не адреса" },
    { type: "slides", command: "sideways" },
    { type: "media", command: "stop" },
    { type: "media" },
    { type: "set_volume", level: -1 },
    { type: "set_volume", level: 101 },
    { type: "set_volume", level: 50.5 },
    { type: "set_volume", level: "50" },
    { type: "mute", muted: 1 },
    { type: "power", command: "restart" },
    { type: "open_app", appId: "calc.exe" },
    { type: "open_app", path: "C:/Windows/System32/calc.exe" },
    { type: "open_file", fileId: randomUUID(), path: "C:/secret.txt" },
    { ...next, extra: 1 },
  ];
  for (const action of badActions) {
    const reply = await send(controller, "command:execute", { commandId: randomUUID(), deviceId, action });
    assert.deepEqual(reply, { ok: false, error: "invalid_data" }, JSON.stringify(action));
  }
  // Правильна команда йде останньою: якби погані пройшли, лічильник був би більший.
  const last = receive(pc, "command:execute");
  const action = { type: "open_url", url: "https://example.com/" };
  assert.deepEqual(await send(controller, "command:execute", { commandId: randomUUID(), deviceId, action }), { ok: true });
  await last;
  assert.equal(received, 1);
});

test("чорний екран, музика, звук, живлення, програми й файли доходять до ПК", async () => {
  const { pc, controller, deviceId } = await connectPair();
  for (const action of [
    { type: "slides", command: "black" },
    { type: "media", command: "play_pause" },
    { type: "media", command: "next" },
    { type: "media", command: "previous" },
    { type: "set_volume", level: 0 },
    { type: "set_volume", level: 100 },
    { type: "mute", muted: true },
    { type: "power", command: "lock" },
    { type: "power", command: "sleep" },
    { type: "power", command: "shutdown" },
    { type: "open_app", appId: randomUUID() },
    { type: "open_file", fileId: randomUUID() },
  ]) {
    const received = receive(pc, "command:execute");
    assert.deepEqual(await send(controller, "command:execute", { commandId: randomUUID(), deviceId, action }), { ok: true });
    assert.deepEqual((await received).action, action);
  }
});

test("гучність ПК бачить лише його власник і лише поки ПК онлайн", async () => {
  const { pc, controller } = await connectPair();
  const stranger = connect({ token: "foreign-token" });
  assert.deepEqual(await receive(stranger, "device:status"), { devices: [] });
  stranger.on("device:status", () => assert.fail("чужий пульт отримав статус"));

  for (const bad of [{ level: 101, muted: false }, { level: 5.5, muted: false }, { level: 5 }, null]) {
    assert.deepEqual(await send(pc, "device:sound", bad), { ok: false, error: "invalid_data" });
  }
  const sound = { level: 40, muted: true };
  assert.deepEqual(await send(controller, "device:sound", sound), { ok: false, error: "forbidden" });

  const changed = receive(controller, "device:status");
  assert.deepEqual(await send(pc, "device:sound", sound), { ok: true });
  assert.deepEqual(await changed, { devices: [status(ids.pc, "ПК", true, sound)] });

  const offline = receive(controller, "device:status");
  pc.disconnect();
  assert.deepEqual(await offline, { devices: [status(ids.pc, "ПК", false)] });
});

test("список програм бачить лише власник, а шлях сервер не приймає", async () => {
  const { pc, controller } = await connectPair();
  const stranger = connect({ token: "foreign-token" });
  await receive(stranger, "device:status");
  stranger.on("device:status", () => assert.fail("чужий пульт отримав список"));

  const item: LaunchItem = { id: randomUUID(), kind: "file", name: "Захист" };
  const withPath = { items: [{ ...item, path: "C:/Docs/Захист.pptx" }] };
  const tooMany = { items: Array.from({ length: 31 }, () => item) };
  for (const bad of [withPath, tooMany, { items: [{ ...item, kind: "shell" }] }, null]) {
    assert.deepEqual(await send(pc, "device:items", bad), { ok: false, error: "invalid_data" });
  }
  assert.deepEqual(await send(controller, "device:items", { items: [item] }), { ok: false, error: "forbidden" });

  const changed = receive(controller, "device:status");
  assert.deepEqual(await send(pc, "device:items", { items: [item] }), { ok: true });
  assert.deepEqual(await changed, { devices: [status(ids.pc, "ПК", true, null, [item])] });

  const offline = receive(controller, "device:status");
  pc.disconnect();
  assert.deepEqual(await offline, { devices: [status(ids.pc, "ПК", false)] });
});

test("ПК не може надсилати команди, а пульт не може звітувати за ПК", async () => {
  const { pc, controller, deviceId } = await connectPair();
  const commandId = randomUUID();
  const forbidden = { ok: false, error: "forbidden" };
  assert.deepEqual(await send(pc, "command:execute", { commandId, deviceId, action: next }), forbidden);
  assert.deepEqual(await send(controller, "command:result", { commandId, ok: true }), forbidden);
});

test("пульт не бачить чужий ПК і не може ним керувати", async () => {
  const { controller } = await connectPair();
  const foreignPc = await connectPc("foreign-key");
  let received = 0;
  foreignPc.on("command:execute", () => received++);

  // Відповідь така сама, як для вимкненого ПК.
  const command = { commandId: randomUUID(), deviceId: ids.foreignPc, action: next };
  assert.deepEqual(await send(controller, "command:execute", command), { ok: false, error: "device_offline" });

  // Наступна зміна списку теж не містить чужого ПК.
  const devices = receive(controller, "device:status");
  await connectPc("second-key");
  assert.deepEqual(await devices, {
    devices: [status(ids.pc, "ПК", true), status(ids.secondPc, "Другий", true)],
  });
  assert.equal(received, 0);
});

test("невідомий токен відхиляється, а збій бази не вважається виходом", async () => {
  for (const [auth, message] of [
    [{}, "unauthorized"],
    [{ token: "unknown" }, "unauthorized"],
    [{ token: "broken-database" }, "internal_error"],
  ] as const) {
    const client = connect(auth);
    assert.equal((await receive(client, "connect_error")).message, message);
    assert.equal(client.connected, false);
  }
});

test("нове з'єднання того самого ПК замінює старе", async () => {
  const { pc, controller, deviceId } = await connectPair();
  const closed = receive(pc, "disconnect");
  const devices = receive(controller, "device:status");
  const newPc = await connectPc("pc-key");
  await closed;
  // ПК не стає офлайн і не дублюється.
  assert.deepEqual(await devices, { devices: [status(deviceId, "ПК", true)] });

  const command = receive(newPc, "command:execute");
  const reply = await send(controller, "command:execute", { commandId: randomUUID(), deviceId, action: next });
  assert.deepEqual(reply, { ok: true });
  await command;
});

test("після скасування токена з'єднання пульта закривається", async () => {
  const { pc, controller } = await connectPair();
  const closed = receive(controller, "disconnect");
  relay.disconnectToken("owner-hash");
  assert.equal(await closed, "io server disconnect");
  assert.equal(pc.connected, true);
});

test("інший ПК не може підробити результат, а повтор команди відхиляється", async () => {
  const { controller, deviceId } = await connectPair();
  const other = await connectPc("second-key");
  const command = { commandId: randomUUID(), deviceId, action: next };
  await send(controller, "command:execute", command);
  assert.deepEqual(await send(controller, "command:execute", command), { ok: false, error: "duplicate_command" });
  assert.deepEqual(await send(other, "command:result", { commandId: command.commandId, ok: true }), {
    ok: false,
    error: "unknown_command",
  });
});

test("якщо ПК мовчить, пульт отримує timeout", async () => {
  const { controller, deviceId } = await connectPair();
  const commandId = randomUUID();
  const result = receive(controller, "command:result");
  await send(controller, "command:execute", { commandId, deviceId, action: next });
  assert.deepEqual(await result, { commandId, ok: false, error: "timeout" });
});

test("вимкнений ПК лишається у списку як офлайн, а після повернення знову онлайн", async () => {
  const { pc, controller, deviceId } = await connectPair();
  const offline = receive(controller, "device:status");
  pc.disconnect();
  assert.deepEqual(await offline, { devices: [status(deviceId, "ПК", false)] });
  const reply = await send(controller, "command:execute", { commandId: randomUUID(), deviceId, action: next });
  assert.deepEqual(reply, { ok: false, error: "device_offline" });

  const online = receive(controller, "device:status");
  await connectPc("pc-key");
  assert.deepEqual(await online, { devices: [status(deviceId, "ПК", true)] });
});
