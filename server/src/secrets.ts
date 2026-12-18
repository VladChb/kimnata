import { createHash, randomBytes } from "node:crypto";

// 256 випадкових бітів: таке значення неможливо підібрати.
export function createSecret(): string {
  return randomBytes(32).toString("base64url");
}

// Для випадкових значень вистачає швидкого SHA-256.
// Паролі хешує password.ts, бо їх вигадують люди.
export function hashSecret(secret: string): string {
  return createHash("sha256").update(secret).digest("hex");
}
