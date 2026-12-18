import rateLimit from "@fastify/rate-limit";
import type { IncomingHttpHeaders } from "node:http";
import Fastify from "fastify";
import type pg from "pg";
import { Server } from "socket.io";
import { registerAuth } from "./auth.ts";
import { createAuthenticate } from "./clients.ts";
import { listDevices, markDeviceSeen, registerDevices } from "./devices.ts";
import { registerGuestPage } from "./guest-page.ts";
import { handleErrors } from "./http.ts";
import { registerPairing } from "./pairing.ts";
import { registerQuizzes } from "./quizzes.ts";
import { registerRelay, type RelayServer } from "./relay.ts";
import { registerSessionResults } from "./session-results.ts";
import { createSessions, registerSessions } from "./sessions.ts";
import { registerTemplateRunner } from "./template-runner.ts";
import { startScheduler } from "./template-scheduler.ts";
import { registerTemplates } from "./templates.ts";

interface AppOptions {
  db: pg.Pool;
  commandTimeoutMs?: number;
  deviceWaitMs?: number;
  attemptsPerMinute?: number;
  // Часовий пояс розкладу. Без нього розклад не працює: так тести
  // не запускають справжні шаблони з тієї самої бази.
  scheduleTimeZone?: string;
  pingIntervalMs?: number;
  pingTimeoutMs?: number;
  // Папка зі зібраною сторінкою учасника. Тестам вона не потрібна.
  guestPage?: string;
}

// Сторінку учасника відкривають із цього самого сервера.
function isSameOrigin({ origin, host }: IncomingHttpHeaders): boolean {
  return URL.canParse(origin ?? "") && new URL(origin!).host === host;
}

export function buildApp({
  db,
  commandTimeoutMs = 5000,
  // Скільки шаблон чекає на офлайн-пристрій.
  deviceWaitMs = 120_000,
  attemptsPerMinute = 10,
  scheduleTimeZone,
  // Разом це найдовший час, за який сервер помітить зникнення мережі: 15 секунд.
  pingIntervalMs = 10_000,
  pingTimeoutMs = 5_000,
  guestPage,
}: AppOptions) {
  const app = Fastify({ bodyLimit: 10_000 });

  const io: RelayServer = new Server(app.server, {
    // Браузер завжди додає Origin до WebSocket, а наш застосунок ні.
    // Так чужий сайт не зможе підключитися навіть до кімнати.
    allowRequest: (request, callback) => {
      const { headers } = request;
      callback(null, headers.origin === undefined || isSameOrigin(headers));
    },
    maxHttpBufferSize: 10_000,
    pingInterval: pingIntervalMs,
    pingTimeout: pingTimeoutMs,
  });
  // Основний канал лише для застосунку. Браузеру доступний тільки /guest.
  io.use((socket, next) => {
    next(socket.handshake.headers.origin === undefined ? undefined : new Error("unauthorized"));
  });
  const relay = registerRelay(
    io,
    createAuthenticate(db),
    {
      list: (userId) => listDevices(db, userId),
      markSeen: (deviceId) => markDeviceSeen(db, deviceId),
    },
    commandTimeoutMs,
  );
  const runner = registerTemplateRunner(io, db, relay, deviceWaitMs);
  const sessions = createSessions(io, db);
  const scheduler = scheduleTimeZone && startScheduler(db, scheduleTimeZone, runner.start);

  app.get("/health", () => ({ status: "ok" }));
  void app.register(async (scope) => {
    await scope.register(rateLimit, { global: false });
    handleErrors(scope);
    await registerAuth(scope, db, attemptsPerMinute, relay.disconnectToken);
    registerPairing(scope, db, attemptsPerMinute);
    registerDevices(scope, db, relay);
    registerTemplates(scope, db, runner);
    registerQuizzes(scope, db);
    registerSessions(scope, db, sessions);
    registerSessionResults(scope, db, sessions);
  });

  if (guestPage) registerGuestPage(app, guestPage);

  // Закриваємо з'єднання Socket.IO до зупинки HTTP-сервера.
  app.addHook("preClose", async () => {
    if (scheduler) scheduler.stop();
    runner.interruptAll();
    sessions.closeAll();
    await io.close();
    await runner.flush();
    await relay.flush();
    await sessions.flush();
  });

  return app;
}
