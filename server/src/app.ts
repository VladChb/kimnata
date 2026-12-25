import rateLimit from "@fastify/rate-limit";
import type { IncomingHttpHeaders } from "node:http";
import Fastify from "fastify";
import type pg from "pg";
import { Server } from "socket.io";
import { registerAssistant, type SuggestQuestions } from "./assistant.ts";
import { registerAuth } from "./auth.ts";
import { createAuthenticate } from "./clients.ts";
import { listDevices, markDeviceSeen, registerDevices } from "./devices.ts";
import { registerGuestPage, registerWebApp } from "./guest-page.ts";
import { handleErrors } from "./http.ts";
import { registerPairing } from "./pairing.ts";
import { registerQuizzes } from "./quizzes.ts";
import { registerRelay, type RelayServer } from "./relay.ts";
import { registerSessionResults } from "./session-results.ts";
import { createSessions, registerSessions } from "./sessions.ts";
import { registerTemplateRunner } from "./template-runner.ts";
import { startScheduler } from "./template-scheduler.ts";
import { registerTemplates } from "./templates.ts";
import { createWeather, registerWeather, type GetWeather } from "./weather.ts";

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
  // Папки зі зібраною сторінкою учасника й застосунком для браузера.
  // Тестам вони не потрібні.
  guestPage?: string;
  webApp?: string;
  // Немає ключа — немає помічника, решта працює.
  suggestQuestions?: SuggestQuestions | undefined;
  getWeather?: GetWeather;
}

// Сторінку учасника й застосунок для браузера відкривають із цього самого сервера.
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
  webApp,
  suggestQuestions,
  getWeather = createWeather(),
}: AppOptions) {
  const app = Fastify({ bodyLimit: 10_000 });

  const io: RelayServer = new Server(app.server, {
    // Браузер завжди додає Origin до WebSocket, а застосунок на ПК і телефоні ні.
    // Сторінки з нашого сервера пускаємо, чужий сайт не підключиться нікуди.
    // Далі все одно потрібен токен, ключ пристрою чи ключ учасника.
    allowRequest: (request, callback) => {
      const { headers } = request;
      callback(null, headers.origin === undefined || isSameOrigin(headers));
    },
    maxHttpBufferSize: 10_000,
    pingInterval: pingIntervalMs,
    pingTimeout: pingTimeoutMs,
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
  registerWeather(io, getWeather);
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
    registerAssistant(scope, db, suggestQuestions);
  });

  if (guestPage) registerGuestPage(app, guestPage);
  if (webApp) registerWebApp(app, webApp);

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
