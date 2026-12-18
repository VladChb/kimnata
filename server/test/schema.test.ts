import assert from "node:assert/strict";
import { after, afterEach, before, beforeEach, test } from "node:test";
import pg from "pg";

// Кожен тест працює у транзакції, яку наприкінці скасовуємо,
// тому справжні дані в базі не змінюються.
const connectionString = process.env["DATABASE_URL"];
const options = {
  skip: connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу",
};
const client = new pg.Client({ connectionString });

if (connectionString) {
  before(() => client.connect());
  beforeEach(() => client.query("BEGIN"));
  afterEach(() => client.query("ROLLBACK"));
  after(() => client.end());
}

async function addUser(email: string): Promise<string> {
  const result = await client.query<{ id: string }>(
    "INSERT INTO users (email, password_hash) VALUES ($1, 'hash') RETURNING id",
    [email],
  );
  const user = result.rows[0];
  assert.ok(user);
  return user.id;
}

function addDevice(userId: string, platform: string, keyHash: string) {
  return client.query(
    "INSERT INTO devices (user_id, name, platform, key_hash) VALUES ($1, 'ПК', $2, $3)",
    [userId, platform, keyHash],
  );
}

test("пошта унікальна без урахування регістру", options, async () => {
  await addUser("schema-test@example.com");
  await assert.rejects(addUser("Schema-Test@example.com"), { constraint: "users_email_key" });
});

test("невідома платформа відхиляється", options, async () => {
  const userId = await addUser("schema-test@example.com");
  await assert.rejects(addDevice(userId, "ios", "schema-test-1"), {
    constraint: "devices_platform_check",
  });
});

test("два пристрої не можуть мати однаковий ключ", options, async () => {
  const userId = await addUser("schema-test@example.com");
  await addDevice(userId, "windows", "schema-test-1");
  await assert.rejects(addDevice(userId, "linux", "schema-test-1"), {
    constraint: "devices_key_hash_key",
  });
});

test("разом із користувачем видаляються його пристрої", options, async () => {
  const userId = await addUser("schema-test@example.com");
  await addDevice(userId, "windows", "schema-test-1");
  await client.query("DELETE FROM users WHERE id = $1", [userId]);
  const { rowCount } = await client.query("SELECT 1 FROM devices WHERE user_id = $1", [userId]);
  assert.equal(rowCount, 0);
});
