import { existsSync } from "node:fs";
import fastifyStatic from "@fastify/static";
import type { FastifyInstance } from "fastify";

// Браузер виконує лише скрипти з нашого сервера. Навіть якби чужий код
// потрапив у сторінку, наприклад через ім'я учасника, він не запустився б.
const contentSecurityPolicy = [
  "default-src 'self'",
  "base-uri 'none'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join("; ");

// Роздає зібрану сторінку учасника з guest/dist.
export function registerGuestPage(app: FastifyInstance, root: string): void {
  if (!existsSync(root)) {
    console.warn("Сторінку учасника ще не зібрано. Виконайте: npm run build");
    return;
  }
  void app.register(fastifyStatic, {
    root,
    setHeaders: (reply) => {
      reply.header("content-security-policy", contentSecurityPolicy);
      reply.header("x-content-type-options", "nosniff");
    },
  });
}
