import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

describe("шаблони", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let emails: string[];

  beforeEach(() => {
    emails = [];
    app = buildApp({ db, attemptsPerMinute: 20 });
  });
  afterEach(async () => {
    await app.close();
    await db.query("DELETE FROM users WHERE email = ANY($1)", [emails]);
  });
  after(() => db.end());

  type Method = "GET" | "POST" | "PUT" | "DELETE";

  function send(method: Method, url: string, token: string, payload?: object) {
    const headers = { authorization: `Bearer ${token}` };
    return app.inject({ method, url, headers, ...(payload && { payload }) });
  }

  async function addOwner(): Promise<string> {
    const email = `templates-test-${randomUUID()}@example.com`;
    emails.push(email);
    const reply = await app.inject({
      method: "POST",
      url: "/auth/register",
      payload: { email, password: "correct horse" },
    });
    return reply.json().token;
  }

  async function addPc(token: string): Promise<string> {
    const start = await send("POST", "/pairing/start", token, { name: "ПК", platform: "windows" });
    const { code, secret } = start.json();
    await send("POST", "/pairing/confirm", token, { code });
    return (await send("POST", "/pairing/claim", token, { secret })).json().deviceId;
  }

  const mute = { type: "mute", muted: true };
  const clock = { kind: "clock", color: "#FFFFFF", background: "#2B1D45", size: "large" };

  function template(deviceId: string, name = "Захист") {
    return {
      name,
      offlinePolicy: "skip",
      scene: "cinema",
      actions: [
        { deviceId, delaySeconds: 0, action: { type: "open_file", fileId: randomUUID() } },
        { deviceId, delaySeconds: 5, action: mute },
        { deviceId, delaySeconds: 0, action: { type: "set_volume", level: 40 } },
      ],
    };
  }

  async function list(token: string) {
    return (await send("GET", "/templates", token)).json().templates;
  }

  test("шаблон зберігається з порядком дій, змінюється й видаляється", async () => {
    const token = await addOwner();
    const input = template(await addPc(token));
    const created = await send("POST", "/templates", token, { ...input, name: "  Захист " });
    assert.equal(created.statusCode, 201);
    const { id } = created.json();
    assert.deepEqual(created.json(), { id, schedule: null, ...input });
    assert.deepEqual(await list(token), [{ id, schedule: null, ...input }]);

    const changed = { name: "Ніч", offlinePolicy: "wait", scene: "night", actions: input.actions.toReversed().slice(0, 2) };
    const updated = await send("PUT", `/templates/${id}`, token, changed);
    assert.deepEqual(updated.json(), { id, schedule: null, ...changed });
    assert.deepEqual(await list(token), [{ id, schedule: null, ...changed }]);

    assert.equal((await send("DELETE", `/templates/${id}`, token)).statusCode, 204);
    assert.deepEqual(await list(token), []);
    assert.equal((await send("DELETE", `/templates/${id}`, token)).statusCode, 404);
  });

  test("копія не залежить від оригіналу, а її назва не задовга", async () => {
    const token = await addOwner();
    const input = template(await addPc(token), "Я".repeat(50));
    const { id } = (await send("POST", "/templates", token, input)).json();
    const copy = await send("POST", `/templates/${id}/copy`, token);
    assert.equal(copy.statusCode, 201);
    const { id: copyId, name, actions } = copy.json();
    assert.equal(name, `${"Я".repeat(42)} (копія)`);
    assert.deepEqual(actions, input.actions);

    await send("DELETE", `/templates/${id}`, token);
    assert.deepEqual(await list(token), [{ ...input, schedule: null, id: copyId, name }]);
  });

  test("чужий шаблон не можна побачити, змінити, скопіювати чи видалити", async () => {
    const owner = await addOwner();
    const input = template(await addPc(owner));
    const { id } = (await send("POST", "/templates", owner, input)).json();

    const stranger = await addOwner();
    const own = template(await addPc(stranger));
    assert.deepEqual(await list(stranger), []);
    for (const reply of [
      await send("PUT", `/templates/${id}`, stranger, own),
      await send("POST", `/templates/${id}/copy`, stranger),
      await send("DELETE", `/templates/${id}`, stranger),
    ]) {
      assert.equal(reply.statusCode, 404);
      assert.deepEqual(reply.json(), { error: "template_not_found" });
    }
    assert.equal((await send("GET", "/templates", "wrong")).statusCode, 401);
    assert.equal((await send("POST", "/templates", "wrong", input)).statusCode, 401);
    assert.deepEqual(await list(owner), [{ id, schedule: null, ...input }]);
  });

  test("чужий пристрій не можна додати, а невдала зміна нічого не псує", async () => {
    const owner = await addOwner();
    const deviceId = await addPc(owner);
    const input = template(deviceId);
    const { id } = (await send("POST", "/templates", owner, input)).json();

    const foreignPc = await addPc(await addOwner());
    const mixed = {
      ...template(deviceId),
      actions: [...input.actions, { deviceId: foreignPc, delaySeconds: 0, action: mute }],
    };
    for (const reply of [
      await send("POST", "/templates", owner, mixed),
      await send("PUT", `/templates/${id}`, owner, mixed),
    ]) {
      assert.equal(reply.statusCode, 404);
      assert.deepEqual(reply.json(), { error: "device_not_found" });
    }
    assert.deepEqual(await list(owner), [{ id, schedule: null, ...input }]);
  });

  test("заборонені дії та неправильні дані відхиляються", async () => {
    const token = await addOwner();
    const deviceId = await addPc(token);
    const valid = template(deviceId);
    const withAction = (action: object, delaySeconds: unknown = 0) => ({
      ...valid,
      actions: [{ deviceId, delaySeconds, action }],
    });
    const bad = [
      withAction({ type: "shell", command: "calc" }),
      withAction({ type: "open_url", url: "file:///C:/Windows/System32/calc.exe" }),
      withAction({ type: "open_file", path: "C:/a.txt" }),
      withAction(mute, -1),
      withAction(mute, 3601),
      withAction(mute, 1.5),
      { ...valid, name: " " },
      { ...valid, offlinePolicy: "ignore" },
      { ...valid, scene: "beach" },
      withAction({ type: "show_widget", widget: { kind: "web", url: "https://example.com" } }),
      withAction({ type: "show_widget", widget: { ...clock, color: "red" } }),
      withAction({ type: "show_widget", widget: { ...clock, size: "huge" } }),
      withAction({ type: "show_widget", widget: { ...clock, kind: "timer", seconds: 0 } }),
      withAction({ type: "show_widget", widget: { kind: "photo", path: "C:/a.png", background: "#000000", size: "large" } }),
      { ...valid, actions: [] },
      { ...valid, actions: Array.from({ length: 51 }, () => valid.actions[1]) },
      { ...valid, userId: randomUUID() },
    ];
    for (const payload of bad) {
      const reply = await send("POST", "/templates", token, payload);
      assert.equal(reply.statusCode, 400, JSON.stringify(payload).slice(0, 200));
    }
    assert.equal((await send("PUT", "/templates/не-номер", token, valid)).statusCode, 400);
    assert.deepEqual(await list(token), []);
  });

  test("найбільший шаблон поміщається в запит", async () => {
    const token = await addOwner();
    const deviceId = await addPc(token);
    const url = `https://example.com/${"a".repeat(2000)}`;
    const actions = Array.from({ length: 50 }, () => ({
      deviceId,
      delaySeconds: 0,
      action: { type: "open_url", url },
    }));
    const reply = await send("POST", "/templates", token, { ...template(deviceId), actions });
    assert.equal(reply.statusCode, 201);
    assert.equal(reply.json().actions.length, 50);
  });

  test("разом із пристроєм зникають лише його дії", async () => {
    const token = await addOwner();
    const first = await addPc(token);
    const second = await addPc(token);
    const input = template(first);
    const kept = { deviceId: second, delaySeconds: 1, action: mute };
    const { id } = (
      await send("POST", "/templates", token, { ...input, actions: [...input.actions, kept] })
    ).json();

    await send("DELETE", `/devices/${first}`, token);
    assert.deepEqual(await list(token), [{ ...input, schedule: null, id, actions: [kept] }]);
    await send("DELETE", `/devices/${second}`, token);
    assert.deepEqual(await list(token), [{ ...input, schedule: null, id, actions: [] }]);
  });
});
