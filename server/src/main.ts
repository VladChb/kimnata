import { networkInterfaces } from "node:os";
import { buildApp } from "./app.ts";

const port = Number(process.env["PORT"] ?? 3000);
const app = buildApp();

// 0.0.0.0 означає «слухати всі мережі», інакше телефон не підключиться.
await app.listen({ port, host: "0.0.0.0" });

console.log(`Сервер запущено. Порт ${port}. Адреси для застосунку:`);
for (const [name, addresses] of Object.entries(networkInterfaces())) {
  for (const item of addresses ?? []) {
    if (item.family === "IPv4") console.log(`  http://${item.address}:${port}  (${name})`);
  }
}
