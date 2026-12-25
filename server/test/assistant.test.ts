import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { buildApp } from "../src/app.ts";
import type { SuggestQuestions } from "../src/assistant.ts";
import { createPool } from "../src/db.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

const good = { text: "Столиця Франції?", options: ["Париж", "Рим"], correctOption: 0, explanation: "" };

// Справжню модель тести не викликають: кожен запит коштує грошей.
describe("ШІ-помічник", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let email: string;
  let token: string;

  async function start(suggestQuestions?: SuggestQuestions) {
    app = buildApp({ db, attemptsPerMinute: 20, suggestQuestions });
    const reply = await app.inject({
      method: "POST",
      url: "/auth/register",
      payload: { email, password: "correct horse" },
    });
    token = reply.json().token;
  }

  async function ask(payload: object, authorization = `Bearer ${token}`) {
    const reply = await app.inject({
      method: "POST",
      url: "/assistant/questions",
      headers: { authorization },
      payload,
    });
    return [reply.statusCode, reply.json()] as const;
  }

  const isEnabled = async () =>
    (await app.inject({ url: "/assistant", headers: { authorization: `Bearer ${token}` } })).json();

  beforeEach(() => {
    email = `assistant-test-${randomUUID()}@example.com`;
  });
  afterEach(async () => {
    await app.close();
    await db.query("DELETE FROM users WHERE email = $1", [email]);
  });
  after(() => db.end());

  test("без ключа помічник вимкнений", async () => {
    await start();
    assert.deepEqual(await isEnabled(), { enabled: false });
    assert.deepEqual(await ask({ topic: "Міста", count: 2 }), [404, { error: "assistant_disabled" }]);
  });

  test("невдалі питання відкидаються, зайвих немає", async () => {
    await start(async () => [
      { ...good, correctOption: 5 },
      { ...good, options: ["Так", "так"] },
      { ...good, text: "я".repeat(301) },
      good,
      { ...good, text: "Друге?" },
      { ...good, text: "Третє?" },
    ]);
    assert.deepEqual(await isEnabled(), { enabled: true });
    assert.deepEqual(await ask({ topic: "Міста", count: 2 }), [
      200,
      { questions: [good, { ...good, text: "Друге?" }] },
    ]);
  });

  test("сторонній і неправильний запит до моделі не доходять", async () => {
    let calls = 0;
    await start(async () => {
      calls++;
      return [good];
    });
    assert.equal((await ask({ topic: "Міста", count: 2 }, "Bearer x"))[0], 401);
    for (const data of [{ topic: " ", count: 2 }, { topic: "Міста", count: 11 }, { topic: "Міста" }]) {
      assert.equal((await ask(data))[0], 400);
    }
    assert.equal(calls, 0);
  });

  test("збій моделі й порожня відповідь дають зрозумілу помилку", async () => {
    let isBroken = true;
    await start(async () => {
      if (isBroken) throw new Error("перевірка збою");
      return [];
    });
    assert.deepEqual(await ask({ topic: "Міста", count: 2 }), [502, { error: "assistant_failed" }]);
    isBroken = false;
    assert.deepEqual(await ask({ topic: "Міста", count: 2 }), [502, { error: "assistant_failed" }]);
  });
});
