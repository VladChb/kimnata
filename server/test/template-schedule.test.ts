import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";
import { claimDue, createClock } from "../src/template-scheduler.ts";

const clock = createClock("Europe/Kyiv");

test("місцевий час враховує зиму, літо й день тижня", () => {
  assert.deepEqual(clock(new Date("2026-12-18T21:00:30Z")), {
    minute: "2026-12-18 23:00",
    time: "23:00",
    weekday: 5,
  });
  // Улітку різниця з UTC три години, тому вже настала неділя.
  assert.deepEqual(clock(new Date("2026-07-18T21:05:00Z")), {
    minute: "2026-07-19 00:05",
    time: "00:05",
    weekday: 7,
  });
  assert.throws(() => createClock("Europe/Nowhere"), RangeError);
});

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

describe("розклад шаблону", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let emails: string[];

  beforeEach(() => {
    emails = [];
    app = buildApp({ db, attemptsPerMinute: 50 });
  });
  afterEach(async () => {
    await app.close();
    await db.query("DELETE FROM users WHERE email = ANY($1)", [emails]);
  });
  after(() => db.end());

  function send(method: "GET" | "POST" | "PUT", url: string, token: string, payload?: object) {
    const headers = { authorization: `Bearer ${token}` };
    return app.inject({ method, url, headers, ...(payload && { payload }) });
  }

  async function addTemplate() {
    const email = `schedule-test-${randomUUID()}@example.com`;
    emails.push(email);
    const reply = await app.inject({
      method: "POST",
      url: "/auth/register",
      payload: { email, password: "correct horse" },
    });
    const token: string = reply.json().token;
    const { code, secret } = (await send("POST", "/pairing/start", token, { name: "ПК", platform: "windows" })).json();
    await send("POST", "/pairing/confirm", token, { code });
    const { deviceId } = (await send("POST", "/pairing/claim", token, { secret })).json();
    const actions = [{ deviceId, delaySeconds: 0, action: { type: "mute", muted: true } }];
    const created = await send("POST", "/templates", token, { name: "Ніч", offlinePolicy: "skip", actions });
    return { token, id: created.json().id as string };
  }

  // Шукає шаблони на вказану мить у транзакції, яку скасовує,
  // щоб не зачепити справжні розклади в цій базі.
  async function due(templateId: string, ...moments: string[]): Promise<boolean[]> {
    const client = await db.connect();
    try {
      await client.query("BEGIN");
      const results = [];
      for (const moment of moments) {
        const rows = await claimDue(client, clock(new Date(moment)));
        results.push(rows.some((row) => row.templateId === templateId));
      }
      return results;
    } finally {
      await client.query("ROLLBACK");
      client.release();
    }
  }

  const weekdays = { days: [1, 2, 3, 4, 5], time: "08:30", enabled: true };

  test("шаблон запускається лише у свій день і хвилину, і лише раз", async () => {
    const { token, id } = await addTemplate();
    assert.equal((await send("PUT", `/templates/${id}/schedule`, token, weekdays)).statusCode, 200);
    const [template] = (await send("GET", "/templates", token)).json().templates;
    assert.deepEqual(template.schedule, weekdays);

    const results = await due(
      id,
      "2026-12-18T06:29:59Z", // п'ятниця, ще рано
      "2026-12-18T06:30:05Z", // час настав
      "2026-12-18T06:30:10Z", // та сама хвилина
      "2026-12-18T06:31:00Z", // хвилину пропущено
      "2026-12-19T06:30:00Z", // субота
      "2026-12-21T06:30:00Z", // понеділок
      "2026-07-20T05:30:00Z", // понеділок за літнім часом
    );
    assert.deepEqual(results, [false, true, false, false, false, true, true]);
  });

  test("вимкнений розклад не спрацьовує, а копія шаблону його не має", async () => {
    const { token, id } = await addTemplate();
    await send("PUT", `/templates/${id}/schedule`, token, weekdays);
    const copy = (await send("POST", `/templates/${id}/copy`, token)).json();
    assert.equal(copy.schedule, null);
    assert.deepEqual(await due(copy.id, "2026-12-18T06:30:00Z"), [false]);

    // Зміна самого шаблону розклад не чіпає.
    await send("PUT", `/templates/${id}/schedule`, token, { ...weekdays, enabled: false });
    assert.deepEqual(await due(id, "2026-12-18T06:30:00Z"), [false]);
  });

  test("чужий шаблон і неправильні дані відхиляються", async () => {
    const { token, id } = await addTemplate();
    const stranger = await addTemplate();
    const foreign = await send("PUT", `/templates/${id}/schedule`, stranger.token, weekdays);
    assert.equal(foreign.statusCode, 404);
    assert.equal((await send("PUT", `/templates/${id}/schedule`, "wrong", weekdays)).statusCode, 401);
    for (const bad of [
      { ...weekdays, days: [] },
      { ...weekdays, days: [0] },
      { ...weekdays, days: [1, 1] },
      { ...weekdays, time: "24:00" },
      { ...weekdays, time: "8:30" },
      { ...weekdays, enabled: "yes" },
      { ...weekdays, extra: 1 },
    ]) {
      assert.equal((await send("PUT", `/templates/${id}/schedule`, token, bad)).statusCode, 400, JSON.stringify(bad));
    }
    assert.equal((await send("GET", "/templates", token)).json().templates[0].schedule, null);
  });
});
