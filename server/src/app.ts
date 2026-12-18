import Fastify from "fastify";
import type pg from "pg";
import { Server } from "socket.io";
import { registerAuth } from "./auth.ts";
import { registerRelay } from "./relay.ts";

interface AppOptions {
  db: pg.Pool;
  commandTimeoutMs?: number;
  authAttemptsPerMinute?: number;
}

export function buildApp({ db, commandTimeoutMs = 5000, authAttemptsPerMinute = 10 }: AppOptions) {
  const app = Fastify({ bodyLimit: 10_000 });

  app.get("/health", () => ({ status: "ok" }));
  void app.register((scope) => registerAuth(scope, db, authAttemptsPerMinute));

  const io = new Server(app.server, {
    // Браузер завжди додає Origin до WebSocket, а наш застосунок ні.
    // Так чужий сайт, відкритий на ПК, не зможе надсилати команди.
    allowRequest: (request, callback) => {
      callback(null, request.headers.origin === undefined);
    },
    maxHttpBufferSize: 10_000,
  });
  registerRelay(io, commandTimeoutMs);

  // Закриваємо з'єднання Socket.IO до зупинки HTTP-сервера.
  app.addHook("preClose", async () => {
    await io.close();
  });

  return app;
}
