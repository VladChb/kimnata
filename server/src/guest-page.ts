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

// Застосунок Flutter у браузері малює через WebAssembly (CanvasKit) і
// вставляє власні стилі, тому йому потрібно трохи більше. Усе одно лише
// з нашого сервера: чужі скрипти, шрифти й адреси заборонені.
const webAppSecurityPolicy = [
  "default-src 'self'",
  "script-src 'self' 'wasm-unsafe-eval'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:",
  "base-uri 'self'",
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

// Роздає застосунок для браузера з app/build/web за адресою /app/.
// Він працює з тим самим сервером, з якого відкритий.
export function registerWebApp(app: FastifyInstance, root: string): void {
  if (!existsSync(root)) {
    console.warn("Застосунок для браузера ще не зібрано, адреса /app/ не працює.");
    return;
  }
  void app.register(fastifyStatic, {
    root,
    prefix: "/app/",
    // Другий плагін static не має вдруге додавати reply.sendFile.
    decorateReply: false,
    setHeaders: (reply) => {
      reply.header("content-security-policy", webAppSecurityPolicy);
      reply.header("x-content-type-options", "nosniff");
    },
  });
}
