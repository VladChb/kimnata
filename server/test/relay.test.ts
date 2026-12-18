import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import type { AddressInfo } from "node:net";
import { afterEach, beforeEach, test } from "node:test";
import { io, type Socket } from "socket.io-client";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";

const TIMEOUT_MS = 200;
// Пульт не звертається до бази, тому з'єднання тут ніколи не відкривається.
const db = createPool("postgres://unused@127.0.0.1:1/unused");
const next = { type: "slides", direction: "next" };

let app: ReturnType<typeof buildApp>;
let url: string;
let clients: Socket[];

beforeEach(async () => {
  clients = [];
  app = buildApp({ db, commandTimeoutMs: TIMEOUT_MS });
  await app.listen({ port: 0, host: "127.0.0.1" });
  url = `http://127.0.0.1:${(app.server.address() as AddressInfo).port}`;
});

afterEach(async () => {
  for (const client of clients) client.disconnect();
  await app.close();
});

function connect(): Socket {
  const client = io(url, { transports: ["websocket"], forceNew: true, reconnection: false });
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

async function connectPair() {
  const pc = connect();
  const { deviceId } = await send(pc, "device:hello", { role: "pc", name: "ПК" });
  const controller = connect();
  await send(controller, "device:hello", { role: "controller", name: "Телефон" });
  return { pc, controller, deviceId };
}

test("команда доходить до ПК, а результат до пульта", async () => {
  const { pc, controller, deviceId } = await connectPair();
  const commandId = randomUUID();
  const command = receive(pc, "command:execute");
  assert.deepEqual(await send(controller, "command:execute", { commandId, deviceId, action: next }), { ok: true });
  assert.deepEqual(await command, { commandId, action: next });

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
    { type: "slides", direction: "sideways" },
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

test("ПК і незареєстрований клієнт не можуть надсилати команди", async () => {
  const { pc, deviceId } = await connectPair();
  const command = { commandId: randomUUID(), deviceId, action: next };
  assert.deepEqual(await send(pc, "command:execute", command), { ok: false, error: "forbidden" });
  assert.deepEqual(await send(connect(), "command:execute", command), { ok: false, error: "forbidden" });
});

test("інший ПК не може підробити результат, а повтор команди відхиляється", async () => {
  const { controller, deviceId } = await connectPair();
  const other = connect();
  await send(other, "device:hello", { role: "pc", name: "Інший" });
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

test("після відключення ПК зникає зі списку й команда не проходить", async () => {
  const { pc, controller, deviceId } = await connectPair();
  const status = receive(controller, "device:status");
  pc.disconnect();
  assert.deepEqual(await status, { devices: [] });
  const reply = await send(controller, "command:execute", { commandId: randomUUID(), deviceId, action: next });
  assert.deepEqual(reply, { ok: false, error: "device_offline" });
});

test("з'єднання зі сторінки браузера (є Origin) відхиляється", async () => {
  const client = io(url, {
    transports: ["websocket"],
    forceNew: true,
    reconnection: false,
    extraHeaders: { Origin: "https://evil.example" },
  });
  clients.push(client);
  await receive(client, "connect_error");
  assert.equal(client.connected, false);
});
