import rateLimit from "@fastify/rate-limit";
import Fastify from "fastify";
import type pg from "pg";
import { Server } from "socket.io";
import { registerAuth } from "./auth.ts";
import { createAuthenticate } from "./clients.ts";
import { registerDevices } from "./devices.ts";
import { handleErrors } from "./http.ts";
import { registerPairing } from "./pairing.ts";
import { registerRelay, type RelayServer } from "./relay.ts";

interface AppOptions {
  db: pg.Pool;
  commandTimeoutMs?: number;
  attemptsPerMinute?: number;
}

export function buildApp({ db, commandTimeoutMs = 5000, attemptsPerMinute = 10 }: AppOptions) {
  const app = Fastify({ bodyLimit: 10_000 });

  const io: RelayServer = new Server(app.server, {
    // Браузер завжди додає Origin до WebSocket, а наш застосунок ні.
    // Так чужий сайт, відкритий на ПК, не зможе надсилати команди.
    allowRequest: (request, callback) => {
      callback(null, request.headers.origin === undefined);
    },
    maxHttpBufferSize: 10_000,
  });
  const relay = registerRelay(io, createAuthenticate(db), commandTimeoutMs);

  app.get("/health", () => ({ status: "ok" }));
  void app.register(async (scope) => {
    await scope.register(rateLimit, { global: false });
    handleErrors(scope);
    await registerAuth(scope, db, attemptsPerMinute, relay.disconnectToken);
    registerPairing(scope, db, attemptsPerMinute);
    registerDevices(scope, db);
  });

  // Закриваємо з'єднання Socket.IO до зупинки HTTP-сервера.
  app.addHook("preClose", async () => {
    await io.close();
  });

  return app;
}
