import { randomUUID } from "node:crypto";
import { EventEmitter } from "node:events";
import {
  executeSchema,
  itemsSchema,
  resultSchema,
  soundSchema,
  type Action,
  type CommandResult,
  type ConnectError,
  type ErrorCode,
  type LaunchItem,
  type Reply,
  type Sound,
} from "@kimnata/shared";
import type { DefaultEventsMap, Server, Socket } from "socket.io";
import type { Platform } from "@kimnata/shared/pairing";
import type { Authenticate, Client } from "./clients.ts";

// Дані про пристрої. У тестах базу замінює проста реалізація в пам'яті.
export interface DeviceStore {
  list(userId: string): Promise<{ id: string; name: string; platform: Platform; lastSeenAt: Date | null }[]>;
  markSeen(deviceId: string): Promise<void>;
}

interface SocketData {
  client: Client;
  // Стан ПК. Зникає разом із з'єднанням, тому в базі його немає.
  sound?: Sound;
  items?: LaunchItem[];
}

export type RelayServer = Server<DefaultEventsMap, DefaultEventsMap, DefaultEventsMap, SocketData>;
type RelaySocket = Socket<DefaultEventsMap, DefaultEventsMap, DefaultEventsMap, SocketData>;

interface PendingCommand {
  // Кому віддати результат: пульту або шаблону.
  onResult: (result: CommandResult) => void;
  pcSocketId: string;
  timer: NodeJS.Timeout;
}

function fail(error: ErrorCode): Reply {
  return { ok: false, error };
}

// Назви груп з'єднань у Socket.IO.
export const controllersOf = (userId: string) => `controllers:${userId}`;
const tokenRoom = (tokenHash: string) => `token:${tokenHash}`;

// За serverTime ПК визначає, чи не прострочена команда. Його годинник може помилятися.
const deviceInfo = (name: string) => ({ name, serverTime: Date.now() });

export type Relay = ReturnType<typeof registerRelay>;

// Передає команди від пульта до ПК того самого власника, а результати назад.
export function registerRelay(
  io: RelayServer,
  authenticate: Authenticate,
  store: DeviceStore,
  commandTimeoutMs: number,
) {
  // ПК онлайн. Ключ: deviceId з бази. Map у TypeScript схожий на Dictionary у C#.
  const pcs = new Map<string, RelaySocket>();
  // Ключ: commandId.
  const pending = new Map<string, PendingCommand>();
  // Повідомляє, що ПК підключився. Назва події — його deviceId.
  const connected = new EventEmitter();

  // Запити до бази йдуть по черзі, щоб старіший список не прийшов після новішого.
  let queue = Promise.resolve();

  // Надсилає пультам власника всі його пристрої зі статусом.
  // seenDeviceId: пристрій, який щойно підключився або зник.
  function sendStatus(userId: string, seenDeviceId?: string): void {
    queue = queue
      .then(async () => {
        if (seenDeviceId) await store.markSeen(seenDeviceId);
        const devices = (await store.list(userId)).map(({ id, name, platform, lastSeenAt }) => ({
          deviceId: id,
          name,
          platform,
          online: pcs.has(id),
          lastSeenAt,
          sound: pcs.get(id)?.data.sound ?? null,
          items: pcs.get(id)?.data.items ?? [],
        }));
        io.to(controllersOf(userId)).emit("device:status", { devices });
      })
      .catch((error: unknown) => console.error("Не вдалося надіслати статус:", error));
  }

  function finish(command: PendingCommand, result: CommandResult): void {
    clearTimeout(command.timer);
    pending.delete(result.commandId);
    command.onResult(result);
  }

  // Для чужого ПК відповідь така сама, як для вимкненого,
  // щоб не підказувати, що він існує.
  function findPc(userId: string, deviceId: string): RelaySocket | undefined {
    const pc = pcs.get(deviceId);
    return pc?.data.client.userId === userId ? pc : undefined;
  }

  function sendCommand(
    pc: RelaySocket,
    commandId: string,
    action: Action,
    onResult: PendingCommand["onResult"],
  ): void {
    const entry: PendingCommand = {
      onResult,
      pcSocketId: pc.id,
      timer: setTimeout(() => {
        finish(entry, { commandId, ok: false, error: "timeout" });
      }, commandTimeoutMs),
    };
    pending.set(commandId, entry);
    // Після цього часу пульт уже бачить timeout, тому виконувати команду не можна.
    const expiresAt = Date.now() + commandTimeoutMs;
    pc.emit("command:execute", { commandId, action, expiresAt });
  }

  // Виконується до події connection: без токена чи ключа далі не пройти.
  io.use((socket, next) => {
    const reject = (error: ConnectError) => next(new Error(error));
    authenticate(socket.handshake.auth).then(
      (client) => {
        if (!client) return reject("unauthorized");
        socket.data.client = client;
        next();
      },
      (error: unknown) => {
        console.error("Не вдалося перевірити з'єднання:", error);
        reject("internal_error");
      },
    );
  });

  io.on("connection", (socket) => {
    const { client } = socket.data;

    // Дані з мережі мають тип unknown, доки їх не перевірить схема.
    function handle(event: string, handler: (data: unknown) => Reply): void {
      socket.on(event, (data: unknown, ack: unknown) => {
        const reply = handler(data);
        if (typeof ack === "function") ack(reply);
      });
    }

    if (client.role === "controller") {
      void socket.join([controllersOf(client.userId), tokenRoom(client.tokenHash)]);
      sendStatus(client.userId);
    } else {
      // Після розриву мережі старе з'єднання ще може вважатися живим, тому замінюємо його.
      const previous = pcs.get(client.deviceId);
      pcs.set(client.deviceId, socket);
      previous?.disconnect();
      // Назву могли змінити, поки ПК був вимкнений.
      socket.emit("device:info", deviceInfo(client.name));
      sendStatus(client.userId, client.deviceId);
      connected.emit(client.deviceId);
    }

    handle("command:execute", (data) => {
      if (client.role !== "controller") return fail("forbidden");
      const command = executeSchema.safeParse(data);
      if (!command.success) return fail("invalid_data");

      const { commandId, deviceId, action } = command.data;
      const pc = findPc(client.userId, deviceId);
      if (!pc) return fail("device_offline");
      if (pending.has(commandId)) return fail("duplicate_command");

      sendCommand(pc, commandId, action, (result) => socket.emit("command:result", result));
      return { ok: true };
    });

    handle("command:result", (data) => {
      if (client.role !== "pc") return fail("forbidden");
      const result = resultSchema.safeParse(data);
      if (!result.success) return fail("invalid_data");

      const command = pending.get(result.data.commandId);
      if (command?.pcSocketId !== socket.id) return fail("unknown_command");
      finish(command, result.data);
      return { ok: true };
    });

    handle("device:sound", (data) => {
      if (client.role !== "pc") return fail("forbidden");
      const sound = soundSchema.safeParse(data);
      if (!sound.success) return fail("invalid_data");
      socket.data.sound = sound.data;
      sendStatus(client.userId);
      return { ok: true };
    });

    handle("device:items", (data) => {
      if (client.role !== "pc") return fail("forbidden");
      const list = itemsSchema.safeParse(data);
      if (!list.success) return fail("invalid_data");
      socket.data.items = list.data.items;
      sendStatus(client.userId);
      return { ok: true };
    });

    socket.on("disconnect", () => {
      if (client.role !== "pc") return;
      for (const [commandId, command] of pending) {
        if (command.pcSocketId === socket.id) {
          finish(command, { commandId, ok: false, error: "device_offline" });
        }
      }
      // Якщо цей ПК уже підключився знову, його нове з'єднання не чіпаємо.
      if (pcs.get(client.deviceId) !== socket) return;
      pcs.delete(client.deviceId);
      sendStatus(client.userId, client.deviceId);
    });
  });

  return {
    // Чекає, доки запишуться останні зміни. Потрібно перед зупинкою сервера.
    flush: () => queue,

    isOnline: (userId: string, deviceId: string) => findPc(userId, deviceId) !== undefined,

    // Надсилає команду від імені сервера й чекає на результат.
    execute(userId: string, deviceId: string, action: Action): Promise<CommandResult> {
      const commandId = randomUUID();
      const pc = findPc(userId, deviceId);
      if (!pc) return Promise.resolve({ commandId, ok: false, error: "device_offline" });
      return new Promise((resolve) => sendCommand(pc, commandId, action, resolve));
    },

    // Завершується, коли ПК підключився, минув час або очікування зупинили.
    waitForPc(deviceId: string, timeoutMs: number, signal: AbortSignal): Promise<void> {
      return new Promise((resolve) => {
        const done = () => {
          clearTimeout(timer);
          connected.off(deviceId, done);
          signal.removeEventListener("abort", done);
          resolve();
        };
        const timer = setTimeout(done, timeoutMs);
        connected.on(deviceId, done);
        signal.addEventListener("abort", done);
      });
    },

    deviceRenamed(userId: string, deviceId: string, name: string): void {
      pcs.get(deviceId)?.emit("device:info", deviceInfo(name));
      sendStatus(userId);
    },

    deviceRemoved(userId: string, deviceId: string): void {
      const pc = pcs.get(deviceId);
      pc?.emit("device:removed");
      pc?.disconnect();
      sendStatus(userId);
    },

    // Після виходу токен не діє, тому закриваємо і вже відкриті з'єднання.
    disconnectToken(tokenHash: string): void {
      io.in(tokenRoom(tokenHash)).disconnectSockets();
    },
  };
}
