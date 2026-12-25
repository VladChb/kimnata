import { networkInterfaces } from "node:os";
import { fileURLToPath } from "node:url";
import { buildApp } from "./app.ts";
import { createAssistant } from "./assistant.ts";
import { createPool } from "./db.ts";

const port = Number(process.env["PORT"] ?? 3000);
const assistantKey = process.env["ANTHROPIC_API_KEY"];
const db = createPool(process.env["DATABASE_URL"]);
const app = buildApp({
  db,
  scheduleTimeZone: process.env["TIME_ZONE"] ?? "Europe/Kyiv",
  guestPage: fileURLToPath(new URL("../../guest/dist", import.meta.url)),
  webApp: fileURLToPath(new URL("../../app/build/web", import.meta.url)),
  suggestQuestions: assistantKey ? createAssistant(assistantKey) : undefined,
});

// 0.0.0.0 означає «слухати всі мережі», інакше телефон не підключиться.
await app.listen({ port, host: "0.0.0.0" });

console.log(`Сервер запущено. Порт ${port}. Адреси для застосунку та учасників:`);
for (const [name, addresses] of Object.entries(networkInterfaces())) {
  for (const item of addresses ?? []) {
    if (item.family === "IPv4") console.log(`  http://${item.address}:${port}  (${name})`);
  }
}

// База могла ще не запуститися, тому лише попереджаємо.
db.query("SELECT 1").catch((error: Error) => {
  console.warn(`База недоступна, ніхто не зможе підключитися: ${error.message}. Запустіть: npm run db`);
});
