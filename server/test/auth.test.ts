import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";
import { hashPassword, verifyPassword } from "../src/password.ts";

const PASSWORD = "correct horse";
const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

test("пароль: правильний підходить, неправильний ні, однакові мають різні хеші", async () => {
  const first = await hashPassword(PASSWORD);
  const second = await hashPassword(PASSWORD);
  assert.notEqual(first, second);
  assert.ok(!first.includes(PASSWORD));
  assert.equal(await verifyPassword(PASSWORD, first), true);
  assert.equal(await verifyPassword("wrong horse", first), false);
  assert.equal(await verifyPassword(PASSWORD, "зіпсований запис"), false);
});

describe("вхід", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let email: string;

  beforeEach(() => {
    app = buildApp({ db, authAttemptsPerMinute: 5 });
    email = `auth-test-${randomUUID()}@example.com`;
  });
  afterEach(async () => {
    await app.close();
    await db.query("DELETE FROM users WHERE email = $1", [email]);
  });
  after(() => db.end());

  function post(url: string, body: object) {
    return app.inject({ method: "POST", url, payload: body });
  }

  function withToken(method: "GET" | "POST", url: string, token: string) {
    return app.inject({ method, url, headers: { authorization: `Bearer ${token}` } });
  }

  test("реєстрація, вхід і вихід", async () => {
    const registered = await post("/auth/register", { email, password: PASSWORD });
    assert.equal(registered.statusCode, 201);
    assert.ok(!registered.body.includes("hash"));

    // Пошта з іншим регістром і пробілами — той самий користувач.
    const login = await post("/auth/login", { email: ` ${email.toUpperCase()} `, password: PASSWORD });
    assert.equal(login.statusCode, 200);
    const { token } = login.json();

    const me = await withToken("GET", "/auth/me", token);
    assert.equal(me.json().user.email, email);

    assert.equal((await withToken("POST", "/auth/logout", token)).statusCode, 204);
    assert.equal((await withToken("GET", "/auth/me", token)).statusCode, 401);
    // Вихід на одному пристрої не впливає на інші.
    assert.equal((await withToken("GET", "/auth/me", registered.json().token)).statusCode, 200);
  });

  test("неправильний пароль і невідома пошта дають однакову відповідь", async () => {
    await post("/auth/register", { email, password: PASSWORD });
    const wrongPassword = await post("/auth/login", { email, password: "wrong horse" });
    const unknownEmail = await post("/auth/login", { email: `x${email}`, password: PASSWORD });
    assert.equal(wrongPassword.statusCode, 401);
    assert.equal(unknownEmail.statusCode, 401);
    assert.equal(wrongPassword.body, unknownEmail.body);
  });

  test("повторна пошта відхиляється", async () => {
    await post("/auth/register", { email, password: PASSWORD });
    const again = await post("/auth/register", { email, password: "another password" });
    assert.equal(again.statusCode, 409);
    assert.deepEqual(again.json(), { error: "email_taken" });
  });

  test("неправильні дані відхиляються", async () => {
    for (const body of [
      {},
      { email: "не пошта", password: PASSWORD },
      { email, password: "short" },
      { email, password: PASSWORD, role: "admin" },
    ]) {
      const reply = await post("/auth/register", body);
      assert.equal(reply.statusCode, 400, JSON.stringify(body));
      assert.deepEqual(reply.json(), { error: "invalid_data" });
    }
  });

  test("часті спроби входу блокуються", async () => {
    for (let i = 0; i < 5; i++) {
      assert.equal((await post("/auth/login", { email, password: "wrong horse" })).statusCode, 401);
    }
    const blocked = await post("/auth/login", { email, password: "wrong horse" });
    assert.equal(blocked.statusCode, 429);
    assert.deepEqual(blocked.json(), { error: "too_many_attempts" });
  });

  test("прострочений і вигаданий токени не діють", async () => {
    const { token, user } = (await post("/auth/register", { email, password: PASSWORD })).json();
    await db.query("UPDATE auth_tokens SET expires_at = now() WHERE user_id = $1", [user.id]);
    assert.equal((await withToken("GET", "/auth/me", token)).statusCode, 401);
    assert.equal((await withToken("GET", "/auth/me", "made-up")).statusCode, 401);
    assert.equal((await app.inject({ url: "/auth/me" })).statusCode, 401);
  });

  test("у базі немає ні пароля, ні токена у відкритому вигляді", async () => {
    const { token, user } = (await post("/auth/register", { email, password: PASSWORD })).json();
    const { rows } = await db.query(
      "SELECT * FROM users JOIN auth_tokens ON user_id = users.id WHERE users.id = $1",
      [user.id],
    );
    assert.equal(rows.length, 1);
    const stored = JSON.stringify(rows);
    assert.ok(!stored.includes(PASSWORD) && !stored.includes(token));
  });
});
