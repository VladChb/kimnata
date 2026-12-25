// Перевіряє, чи все готове до запуску, наприклад на резервному ноутбуці без інтернету.
// npm run check
import { existsSync, readdirSync } from "node:fs";
import { networkInterfaces } from "node:os";
import { createPool } from "../src/db.ts";

const root = new URL("../../", import.meta.url);
const port = Number(process.env["PORT"] ?? 3000);
let problems = 0;

function report(ok: boolean, text: string, fix: string): void {
  console.log(`${ok ? "[так]" : "[ні] "} ${text}${ok ? "" : `\n       Що зробити: ${fix}`}`);
  if (!ok) problems += 1;
}

report(existsSync(new URL(".env", root)), "Файл .env є", "скопіюйте .env.example як .env і впишіть пароль бази");
report(
  existsSync(new URL("node_modules/socket.io", root)),
  "Пакети встановлено",
  "npm.cmd ci (потрібен інтернет, тому зробіть це заздалегідь)",
);
report(existsSync(new URL("guest/dist/index.html", root)), "Сторінку учасника зібрано", "npm.cmd run build");
// Застосунок для браузера необов'язковий: без нього не працює лише адреса /app/.
const hasWebApp = existsSync(new URL("app/build/web/index.html", root));
console.log(
  hasWebApp
    ? "[так] Застосунок для браузера зібрано, адреса /app/"
    : "[    ] Застосунок для браузера не зібрано: у папці app виконайте flutter build web --no-web-resources-cdn --base-href /app/",
);

// Міграції: файли в папці порівнюємо з записами, які node-pg-migrate веде в базі.
const files = readdirSync(new URL("server/migrations/", root))
  .filter((name) => name.endsWith(".sql"))
  .map((name) => name.replace(/\.sql$/, ""));
try {
  const db = createPool(process.env["DATABASE_URL"]);
  try {
    const { rows } = await db.query<{ name: string }>("SELECT name FROM pgmigrations");
    report(true, "База відповідає", "");
    const applied = new Set(rows.map(({ name }) => name));
    const missing = files.filter((name) => !applied.has(name));
    report(missing.length === 0, `Міграції застосовано (${files.length - missing.length} з ${files.length})`, "npm.cmd run migrate");
  } finally {
    await db.end();
  }
} catch (error) {
  const message = error instanceof Error ? error.message : String(error);
  report(false, `База відповідає (${message})`, "запустіть Docker Desktop, потім npm.cmd run db");
}

// Сервер може вже працювати: тоді порт зайнятий саме ним, і це добре.
const health = await fetch(`http://127.0.0.1:${port}/health`).then(
  (reply) => reply.ok,
  () => false,
);
console.log(health ? `[так] Сервер уже працює на порту ${port}` : `[    ] Сервер ще не запущено: npm.cmd run dev`);

console.log("\nАдреси цього комп'ютера для застосунку та учасників:");
for (const [name, addresses] of Object.entries(networkInterfaces())) {
  for (const item of addresses ?? []) {
    if (item.family === "IPv4" && !item.internal) console.log(`  http://${item.address}:${port}  (${name})`);
  }
}

console.log(problems === 0 ? "\nУсе готово." : `\nПроблем: ${problems}. Виправте їх і запустіть перевірку ще раз.`);
process.exit(problems === 0 ? 0 : 1);
