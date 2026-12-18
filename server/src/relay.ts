import {
  executeSchema,
  helloSchema,
  resultSchema,
  type CommandResult,
  type ErrorCode,
  type Reply,
  type Role,
} from "@kimnata/shared";
import type { Server } from "socket.io";

interface Device {
  role: Role;
  name: string;
}

interface PendingCommand {
  controllerId: string;
  pcId: string;
  timer: NodeJS.Timeout;
}

function fail(error: ErrorCode): Reply {
  return { ok: false, error };
}

// Передає команди від пульта до ПК, а результати назад.
export function registerRelay(io: Server, commandTimeoutMs: number): void {
  // Ключ: socket.id. Map у TypeScript схожий на Dictionary у C#.
  const devices = new Map<string, Device>();
  // Ключ: commandId.
  const pending = new Map<string, PendingCommand>();

  function sendStatus(): void {
    const online = [...devices]
      .filter(([, device]) => device.role === "pc")
      .map(([deviceId, device]) => ({ deviceId, name: device.name }));
    io.to("controllers").emit("device:status", { devices: online });
  }

  function finish(command: PendingCommand, result: CommandResult): void {
    clearTimeout(command.timer);
    pending.delete(result.commandId);
    io.to(command.controllerId).emit("command:result", result);
  }

  io.on("connection", (socket) => {
    // Дані з мережі мають тип unknown, доки їх не перевірить схема.
    function handle(event: string, handler: (data: unknown) => Reply): void {
      socket.on(event, (data: unknown, ack: unknown) => {
        const reply = handler(data);
        if (typeof ack === "function") ack(reply);
      });
    }

    handle("device:hello", (data) => {
      const hello = helloSchema.safeParse(data);
      if (!hello.success) return fail("invalid_data");
      if (devices.has(socket.id)) return fail("already_registered");

      devices.set(socket.id, hello.data);
      if (hello.data.role === "controller") void socket.join("controllers");
      sendStatus();
      return { ok: true, deviceId: socket.id };
    });

    handle("command:execute", (data) => {
      if (devices.get(socket.id)?.role !== "controller") return fail("forbidden");
      const command = executeSchema.safeParse(data);
      if (!command.success) return fail("invalid_data");

      const { commandId, deviceId, action } = command.data;
      if (devices.get(deviceId)?.role !== "pc") return fail("device_offline");
      if (pending.has(commandId)) return fail("duplicate_command");

      const entry: PendingCommand = {
        controllerId: socket.id,
        pcId: deviceId,
        timer: setTimeout(() => {
          finish(entry, { commandId, ok: false, error: "timeout" });
        }, commandTimeoutMs),
      };
      pending.set(commandId, entry);
      io.to(deviceId).emit("command:execute", { commandId, action });
      return { ok: true };
    });

    handle("command:result", (data) => {
      if (devices.get(socket.id)?.role !== "pc") return fail("forbidden");
      const result = resultSchema.safeParse(data);
      if (!result.success) return fail("invalid_data");

      const command = pending.get(result.data.commandId);
      if (command?.pcId !== socket.id) return fail("unknown_command");
      finish(command, result.data);
      return { ok: true };
    });

    socket.on("disconnect", () => {
      devices.delete(socket.id);
      for (const [commandId, command] of pending) {
        if (command.pcId === socket.id) {
          finish(command, { commandId, ok: false, error: "device_offline" });
        }
      }
      sendStatus();
    });
  });
}
