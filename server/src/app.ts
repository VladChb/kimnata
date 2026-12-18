import Fastify from "fastify";
import { Server } from "socket.io";
import { registerRelay } from "./relay.ts";

export function buildApp(commandTimeoutMs = 5000) {
  const app = Fastify();

  app.get("/health", () => ({ status: "ok" }));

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
