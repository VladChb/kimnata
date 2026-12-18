import { argon2, randomBytes, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";

const argon2Async = promisify(argon2);

// Мінімальні параметри Argon2id, які радить OWASP: 19 МіБ пам'яті, 2 проходи.
const MEMORY_KIB = 19456;
const PASSES = 2;
const PARALLELISM = 1;
const HASH_BYTES = 32;

function derive(password: string, salt: Buffer, memory: number, passes: number, parallelism: number) {
  return argon2Async("argon2id", {
    message: password,
    nonce: salt,
    memory,
    passes,
    parallelism,
    tagLength: HASH_BYTES,
  });
}

// Сіль випадкова, тому однакові паролі мають різні хеші.
// Параметри зберігаємо поруч із хешем, щоб пізніше їх можна було посилити.
export async function hashPassword(password: string): Promise<string> {
  const salt = randomBytes(16);
  const hash = await derive(password, salt, MEMORY_KIB, PASSES, PARALLELISM);
  return [
    "argon2id",
    MEMORY_KIB,
    PASSES,
    PARALLELISM,
    salt.toString("base64"),
    hash.toString("base64"),
  ].join("$");
}

export async function verifyPassword(password: string, stored: string): Promise<boolean> {
  const [algorithm, memory, passes, parallelism, salt, hash] = stored.split("$");
  if (algorithm !== "argon2id" || !salt || !hash) return false;

  const expected = Buffer.from(hash, "base64");
  const actual = await derive(
    password,
    Buffer.from(salt, "base64"),
    Number(memory),
    Number(passes),
    Number(parallelism),
  );
  // Час порівняння не залежить від того, скільки байтів збіглося.
  return expected.length === actual.length && timingSafeEqual(expected, actual);
}
