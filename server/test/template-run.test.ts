import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import type { AddressInfo } from "node:net";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import type { TemplateRun } from "@kimnata/shared/templates";
import { io, type Socket } from "socket.io-client";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

interface Pc {
  deviceId: string;
  deviceKey: string;
}

describe("запуск шаблону", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let clients: Socket[];
  let emails: string[];
  // Дії, які справді дійшли до ПК, у порядку надходження.
  let executed: { pc: string; level: number; time: number }[];

  async function start(deviceWaitMs = 1000) {
    app = buildApp({ db, attemptsPerMinute: 50, commandTimeoutMs: 300, deviceWaitMs });
    await app.listen({ port: 0, host: "127.0.0.1" });
  }

  beforeEach(async () => {
    clients = [];
    emails = [];
    executed = [];
    await start();
  });
  afterEach(async () => {
    for (const client of clients) client.disconnect();
    await app.close();
    await db.query("DELETE FROM users WHERE email = ANY($1)", [emails]);
  });
  after(() => db.end());

  async function post(url: string, payload: object, token = "") {
    const headers = { authorization: `Bearer ${token}` };
    const reply = await app.inject({ method: "POST", url, payload, headers });
    assert.ok(reply.statusCode < 300, `${url}: ${reply.statusCode}`);
    return reply.statusCode === 204 ? undefined : reply.json();
  }

  async function addOwner(): Promise<string> {
    const email = `run-test-${randomUUID()}@example.com`;
    emails.push(email);
    return (await post("/auth/register", { email, password: "correct horse" })).token;
  }

  async function addPc(token: string, name: string): Promise<Pc> {
    const { code, secret } = await post("/pairing/start", { name, platform: "windows" });
    await post("/pairing/confirm", { code }, token);
    return post("/pairing/claim", { secret });
  }

  // prepare додає слухачів до підключення: сервер може надіслати подію одразу.
  async function connect(auth: object, prepare?: (client: Socket) => void): Promise<Socket> {
    const { port } = app.server.address() as AddressInfo;
    const client = io(`http://127.0.0.1:${port}`, {
      transports: ["websocket"],
      forceNew: true,
      reconnection: false,
      auth,
    });
    clients.push(client);
    prepare?.(client);
    await receive(client, "connect");
    return client;
  }

  async function receive(client: Socket, event: string) {
    const [data] = await once(client as unknown as NodeJS.EventEmitter, event, {
      signal: AbortSignal.timeout(4000),
    });
    return data;
  }

  // Підключає ПК. answer вирішує, що він відповість; null означає мовчання.
  function connectPc(
    { deviceKey }: Pc,
    name: string,
    answer: (level: number) => object | null = () => ({ ok: true }),
  ): Promise<Socket> {
    return connect({ deviceKey }, (pc) => {
      pc.on("command:execute", ({ commandId, action }) => {
        executed.push({ pc: name, level: action.level, time: Date.now() });
        const result = answer(action.level);
        if (result) pc.emit("command:result", { commandId, ...result });
      });
    });
  }

  // Дія «гучність N»: за числом видно, яка саме дія виконалася.
  const step = ({ deviceId }: Pc, level: number, delaySeconds = 0) => ({
    deviceId,
    delaySeconds,
    action: { type: "set_volume", level },
  });

  async function addTemplate(token: string, offlinePolicy: string, actions: object[]): Promise<string> {
    return (await post("/templates", { name: "Тест", offlinePolicy, actions }, token)).id;
  }

  const send = (client: Socket, event: string, data: unknown) => client.timeout(2000).emitWithAck(event, data);

  async function run(controller: Socket, templateId: string): Promise<TemplateRun> {
    const finished = receive(controller, "template:finished");
    assert.equal((await send(controller, "template:run", { templateId })).ok, true);
    return finished;
  }

  // Чекає, доки запуск дійде до потрібного місця.
  function progress(controller: Socket, isExpected: (run: TemplateRun) => boolean): Promise<TemplateRun> {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("потрібний стан не надійшов")), 3000);
      controller.on("template:progress", (run: TemplateRun) => {
        if (!isExpected(run)) return;
        clearTimeout(timer);
        resolve(run);
      });
    });
  }

  async function journal(token: string, templateId: string) {
    const headers = { authorization: `Bearer ${token}` };
    const reply = await app.inject({ url: `/templates/${templateId}/runs`, headers });
    return { status: reply.statusCode, runs: reply.json().runs as TemplateRun[] };
  }

  const states = (run: TemplateRun) => run.steps.map((item) => item.state);
  const levels = () => executed.map((item) => item.level);

  async function setup() {
    const token = await addOwner();
    const first = await addPc(token, "Перший");
    const second = await addPc(token, "Другий");
    return { token, first, second, controller: await connect({ token }) };
  }

  test("дії йдуть по черзі на різні ПК, з паузою, і потрапляють у журнал", async () => {
    const { token, first, second, controller } = await setup();
    await connectPc(first, "Перший");
    await connectPc(second, "Другий");
    const id = await addTemplate(token, "skip", [step(second, 1), step(first, 2, 1), step(second, 3)]);

    const result = await run(controller, id);
    assert.equal(result.state, "finished");
    assert.deepEqual(states(result), ["done", "done", "done"]);
    assert.deepEqual(executed.map(({ pc, level }) => [pc, level]), [["Другий", 1], ["Перший", 2], ["Другий", 3]]);
    assert.ok(executed[1]!.time - executed[0]!.time >= 950, "пауза закоротка");

    const { runs } = await journal(token, id);
    assert.deepEqual(runs, [result]);
    assert.equal(runs[0]!.steps[1]!.deviceName, "Перший");
    assert.ok(runs[0]!.finishedAt);
  });

  test("наступна дія чекає на результат, а помилка не зупиняє решту", async () => {
    const { token, first, controller } = await setup();
    // Перша дія не вдається, на другу ПК не відповідає.
    await connectPc(first, "Перший", (level) =>
      level === 1 ? { ok: false, error: "sound_failed" } : level === 2 ? null : { ok: true },
    );
    const id = await addTemplate(token, "skip", [step(first, 1), step(first, 2), step(first, 3)]);
    const result = await run(controller, id);
    assert.deepEqual(states(result), ["failed", "failed", "done"]);
    assert.deepEqual(result.steps.map((item) => item.error), ["sound_failed", "timeout", undefined]);
    assert.ok(executed[2]!.time - executed[1]!.time >= 250, "не дочекалися відповіді");
  });

  test("правило «пропустити»: без офлайн-ПК виконується решта", async () => {
    const { token, first, second, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "skip", [step(second, 1), step(first, 2)]);
    const result = await run(controller, id);
    assert.equal(result.state, "finished");
    assert.deepEqual(states(result), ["skipped", "done"]);
    assert.equal(result.steps[0]!.error, "device_offline");
  });

  test("правило «зачекати»: дія виконується, коли ПК з'явився", async () => {
    const { token, first, second, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "wait", [step(second, 1), step(first, 2)]);
    const waiting = progress(controller, (item) => item.steps[0]!.state === "waiting");
    const finished = run(controller, id);
    await waiting;
    assert.deepEqual(levels(), []);
    await connectPc(second, "Другий");
    assert.deepEqual(states(await finished), ["done", "done"]);
    assert.deepEqual(levels(), [1, 2]);
  });

  test("правило «зачекати»: на відсутній ПК чекаємо лише раз", async () => {
    const { token, first, second, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "wait", [step(second, 1), step(second, 2), step(first, 3)]);
    const startedAt = Date.now();
    const result = await run(controller, id);
    assert.deepEqual(states(result), ["skipped", "skipped", "done"]);
    assert.ok(Date.now() - startedAt < 1900, "чекали двічі");
  });

  test("правило «скасувати»: якщо хоч один ПК офлайн, не виконується нічого", async () => {
    const { token, first, second, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "cancel", [step(first, 1, 1), step(second, 2)]);
    const result = await run(controller, id);
    assert.equal(result.state, "cancelled");
    assert.deepEqual(states(result), ["skipped", "skipped"]);
    assert.deepEqual(result.steps.map((item) => item.error), [undefined, "device_offline"]);
    assert.deepEqual(levels(), []);
  });

  test("правило «скасувати»: ПК зник під час запуску", async () => {
    const { token, first, second, controller } = await setup();
    await connectPc(first, "Перший");
    const pc = await connectPc(second, "Другий");
    const id = await addTemplate(token, "cancel", [step(first, 1), step(first, 2, 1), step(second, 3)]);
    const paused = progress(controller, (item) => item.steps[1]!.state === "delay");
    const finished = run(controller, id);
    await paused;
    pc.disconnect();
    const result = await finished;
    assert.equal(result.state, "cancelled");
    assert.deepEqual(states(result), ["done", "skipped", "skipped"]);
    assert.deepEqual(levels(), [1]);
  });

  test("зупинка перериває паузу, а другий запуск водночас неможливий", async () => {
    const { token, first, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "skip", [step(first, 1), step(first, 2, 3600)]);
    const paused = progress(controller, (item) => item.steps[1]!.state === "delay");
    const finished = run(controller, id);
    await paused;
    assert.deepEqual(await send(controller, "template:run", { templateId: id }), { ok: false, error: "template_running" });
    assert.equal((await journal(token, id)).runs[0]!.state, "running");

    // Пульт, який підключився посеред запуску, одразу бачить його стан.
    let current: Promise<TemplateRun> | undefined;
    await connect({ token }, (late) => (current = receive(late, "template:progress")));
    assert.equal((await current)?.templateId, id);

    assert.deepEqual(await send(controller, "template:stop", { templateId: id }), { ok: true });
    const result = await finished;
    assert.equal(result.state, "stopped");
    assert.deepEqual(states(result), ["done", "skipped"]);
    assert.deepEqual(await send(controller, "template:stop", { templateId: id }), {
      ok: false,
      error: "template_not_running",
    });
  });

  test("два запити водночас дають один запуск", async () => {
    const { token, first, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "skip", [step(first, 1)]);
    const finished = receive(controller, "template:finished");
    const replies = await Promise.all([1, 2].map(() => send(controller, "template:run", { templateId: id })));
    assert.equal(replies.filter((reply) => reply.ok).length, 1);
    await finished;
    assert.deepEqual(levels(), [1]);
  });

  test("чужий шаблон не можна запустити, зупинити чи побачити в журналі", async () => {
    const { token, first, controller } = await setup();
    const pc = await connectPc(first, "Перший");
    const id = await addTemplate(token, "skip", [step(first, 1, 3600)]);
    const paused = progress(controller, (item) => item.steps[0]!.state === "delay");
    assert.equal((await send(controller, "template:run", { templateId: id })).ok, true);
    await paused;

    const strangerToken = await addOwner();
    const stranger = await connect({ token: strangerToken });
    stranger.onAny((event) => assert.notEqual(event, "template:progress"));
    const data = { templateId: id };
    assert.deepEqual(await send(stranger, "template:run", data), { ok: false, error: "template_not_found" });
    assert.deepEqual(await send(stranger, "template:stop", data), { ok: false, error: "template_not_running" });
    assert.equal((await journal(strangerToken, id)).status, 404);
    assert.equal((await journal("wrong", id)).status, 401);
    // ПК лише виконує команди й не запускає шаблони.
    assert.deepEqual(await send(pc, "template:run", data), { ok: false, error: "forbidden" });
    assert.deepEqual(await send(controller, "template:run", {}), { ok: false, error: "invalid_data" });
    assert.equal((await journal(token, id)).runs[0]!.state, "running");
  });

  test("видалений шаблон більше нічого не виконує", async () => {
    const { token, first, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "skip", [step(first, 1, 1)]);
    const finished = run(controller, id);
    await progress(controller, (item) => item.steps[0]!.state === "delay");
    await app.inject({ method: "DELETE", url: `/templates/${id}`, headers: { authorization: `Bearer ${token}` } });
    assert.equal((await finished).state, "stopped");
    assert.deepEqual(levels(), []);
  });

  test("після зупинки сервера запуск позначено «перервано», і він не продовжується", async () => {
    const { token, first, controller } = await setup();
    await connectPc(first, "Перший");
    const id = await addTemplate(token, "skip", [step(first, 1), step(first, 2, 3600)]);
    const paused = progress(controller, (item) => item.steps[1]!.state === "delay");
    await send(controller, "template:run", { templateId: id });
    await paused;
    await app.close();
    const saved = await db.query("SELECT state FROM template_runs WHERE template_id = $1", [id]);
    assert.deepEqual(saved.rows, [{ state: "interrupted" }]);

    // Аварійна зупинка не встигає змінити запис, тому його виправляє журнал.
    await db.query("INSERT INTO template_runs (template_id, state, steps) VALUES ($1, 'running', '[]')", [id]);
    await start();
    const { runs } = await journal(token, id);
    assert.deepEqual(runs.map((item) => item.state), ["interrupted", "interrupted"]);
    assert.deepEqual(states(runs[1]!), ["done", "skipped"]);
    // Новий запуск після цього можливий.
    assert.equal((await send(await connect({ token }), "template:run", { templateId: id })).ok, true);
  });

  test("журнал зберігає 50 останніх запусків", async () => {
    const { token, first, controller } = await setup();
    const id = await addTemplate(token, "skip", [step(first, 1)]);
    await db.query(
      `INSERT INTO template_runs (template_id, state, steps, started_at)
       SELECT $1, 'finished', '[]', now() - n * interval '1 day' FROM generate_series(1, 55) n`,
      [id],
    );
    const result = await run(controller, id);
    const { runs } = await journal(token, id);
    assert.equal(runs.length, 50);
    assert.equal(runs[0]!.id, result.id);
  });

  test("шаблон без дій не запускається", async () => {
    const { token, first, controller } = await setup();
    const id = await addTemplate(token, "skip", [step(first, 1)]);
    await app.inject({
      method: "DELETE",
      url: `/devices/${first.deviceId}`,
      headers: { authorization: `Bearer ${token}` },
    });
    assert.deepEqual(await send(controller, "template:run", { templateId: id }), { ok: false, error: "template_empty" });
  });
});
