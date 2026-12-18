import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

describe("вікторини", { skip }, () => {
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
    const email = `quizzes-test-${randomUUID()}@example.com`;
    emails.push(email);
    const payload = { email, password: "correct horse" };
    return (await app.inject({ method: "POST", url: "/auth/register", payload })).json().token;
  }

  const capital = {
    text: "Столиця Франції?",
    options: ["Ліон", "Париж", "Ніцца"],
    correctOption: 1,
    explanation: "Париж стоїть на Сені.",
  };
  const sum = { text: "2 + 2?", options: ["4", "5"], correctOption: 0, explanation: "" };
  const quiz = { name: "Розминка", category: "geography", questions: [capital, sum] };

  async function list(token: string) {
    return (await send("GET", "/quizzes", token)).json().quizzes;
  }

  test("вікторина зберігається з порядком питань, змінюється й видаляється", async () => {
    const token = await addOwner();
    const created = await send("POST", "/quizzes", token, { ...quiz, name: "  Розминка " });
    assert.equal(created.statusCode, 201);
    const { id } = created.json();
    assert.deepEqual(created.json(), { id, ...quiz });
    assert.deepEqual(await list(token), [{ id, ...quiz }]);

    const changed = { name: "Фінал", category: "other", questions: [sum, capital] };
    assert.deepEqual((await send("PUT", `/quizzes/${id}`, token, changed)).json(), { id, ...changed });
    assert.deepEqual(await list(token), [{ id, ...changed }]);

    assert.equal((await send("DELETE", `/quizzes/${id}`, token)).statusCode, 204);
    assert.deepEqual(await list(token), []);
    assert.equal((await send("DELETE", `/quizzes/${id}`, token)).statusCode, 404);
  });

  test("копія не залежить від оригіналу, а її назва не задовга", async () => {
    const token = await addOwner();
    const { id } = (await send("POST", "/quizzes", token, { ...quiz, name: "Я".repeat(50) })).json();
    const copy = (await send("POST", `/quizzes/${id}/copy`, token)).json();
    await send("DELETE", `/quizzes/${id}`, token);
    assert.deepEqual(await list(token), [{ ...quiz, id: copy.id, name: `${"Я".repeat(42)} (копія)` }]);
  });

  test("чужу вікторину не можна побачити, змінити, скопіювати чи видалити", async () => {
    const owner = await addOwner();
    const { id } = (await send("POST", "/quizzes", owner, quiz)).json();
    const stranger = await addOwner();
    assert.deepEqual(await list(stranger), []);
    for (const reply of [
      await send("PUT", `/quizzes/${id}`, stranger, { ...quiz, name: "Зламано" }),
      await send("POST", `/quizzes/${id}/copy`, stranger),
      await send("DELETE", `/quizzes/${id}`, stranger),
    ]) {
      assert.equal(reply.statusCode, 404);
      assert.deepEqual(reply.json(), { error: "quiz_not_found" });
    }
    assert.deepEqual(await list(owner), [{ id, ...quiz }]);
  });

  test("без входу відповідь 401", async () => {
    const id = randomUUID();
    for (const reply of [
      await send("GET", "/quizzes", "wrong"),
      await send("POST", "/quizzes", "wrong", quiz),
      await send("PUT", `/quizzes/${id}`, "wrong", quiz),
      await send("DELETE", `/quizzes/${id}`, "wrong"),
      await send("POST", `/quizzes/${id}/copy`, "wrong"),
    ]) {
      assert.equal(reply.statusCode, 401);
    }
  });

  test("неправильні дані відхиляються, а стара вікторина лишається", async () => {
    const token = await addOwner();
    const { id } = (await send("POST", "/quizzes", token, quiz)).json();
    const withQuestion = (change: object) => ({ ...quiz, questions: [{ ...sum, ...change }] });
    for (const broken of [
      { ...quiz, name: " " },
      { ...quiz, category: "magic" },
      { ...quiz, questions: [] },
      { ...quiz, questions: Array(51).fill(sum) },
      { ...quiz, extra: 1 },
      withQuestion({ text: "" }),
      withQuestion({ options: ["4"] }),
      withQuestion({ options: ["1", "2", "3", "4", "5", "6", "7"] }),
      withQuestion({ options: ["Так", " так "] }),
      withQuestion({ options: ["4", " "] }),
      withQuestion({ correctOption: 2 }),
      withQuestion({ correctOption: -1 }),
      withQuestion({ explanation: "а".repeat(501) }),
    ]) {
      const reply = await send("PUT", `/quizzes/${id}`, token, broken);
      assert.equal(reply.statusCode, 400, JSON.stringify(broken).slice(0, 120));
    }
    assert.deepEqual(await list(token), [{ id, ...quiz }]);
  });

  test("найбільша вікторина вміщується в запит", async () => {
    const token = await addOwner();
    const question = {
      text: "я".repeat(300),
      options: ["а", "б", "в", "г", "ґ", "д"].map((letter) => letter.repeat(100)),
      correctOption: 5,
      explanation: "ї".repeat(500),
    };
    const reply = await send("POST", "/quizzes", token, { ...quiz, questions: Array(50).fill(question) });
    assert.equal(reply.statusCode, 201);
    assert.equal(reply.json().questions.length, 50);
  });
});
