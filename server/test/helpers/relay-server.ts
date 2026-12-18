import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { Server } from "socket.io";
import type { Client } from "../../src/clients.ts";
import { registerRelay, type RelayServer } from "../../src/relay.ts";

const PC_ID = "11111111-1111-4111-8111-111111111111";
const SECOND_PC_ID = "22222222-2222-4222-8222-222222222222";
const FOREIGN_PC_ID = "33333333-3333-4333-8333-333333333333";

export const ids = { pc: PC_ID, secondPc: SECOND_PC_ID, foreignPc: FOREIGN_PC_ID };

// Замінює базу: токени та ключі, які «існують» у тестах.
const clients: Record<string, Client> = {
  "owner-token": { role: "controller", userId: "owner", tokenHash: "owner-hash" },
  "foreign-token": { role: "controller", userId: "foreign", tokenHash: "foreign-hash" },
  "pc-key": { role: "pc", userId: "owner", deviceId: PC_ID, name: "ПК" },
  "second-key": { role: "pc", userId: "owner", deviceId: SECOND_PC_ID, name: "Другий" },
  "foreign-key": { role: "pc", userId: "foreign", deviceId: FOREIGN_PC_ID, name: "Чужий" },
};

export const SEEN_AT = "2026-01-01T12:00:00.000Z";

// Справжня передача команд, але без бази. Перевірку за базою тестує access.test.ts.
export async function startRelay(port: number, commandTimeoutMs: number) {
  // Запит /remove-pc імітує видалення ПК власником.
  const http = createServer((request, response) => {
    if (request.url === "/remove-pc") relay.deviceRemoved("owner", PC_ID);
    // Запит /send надсилає ПК команду в обхід сервера: повторну або прострочену.
    // Запит /run надсилає пульту стан запуску шаблону, а /screen — кімнату для великого екрана.
    const event = { "/send": "command:execute", "/run": "template:progress", "/screen": "session:screen" }[request.url ?? ""];
    if (event) {
      let body = "";
      request.on("data", (chunk) => (body += chunk));
      request.on("end", () => io.emit(event, JSON.parse(body)));
    }
    response.end();
  });
  const io: RelayServer = new Server(http);
  // Пристрій з'являється у списку після першого підключення.
  const seen = new Set<string>();
  const relay = registerRelay(
    io,
    async (auth) => {
      const { token, deviceKey } = auth as { token?: string; deviceKey?: string };
      if (token === "broken-database") throw new Error("база недоступна (так задумано в тесті)");
      return clients[token ?? deviceKey ?? ""];
    },
    {
      async list(userId) {
        const devices = [];
        for (const client of Object.values(clients)) {
          if (client.role !== "pc" || client.userId !== userId || !seen.has(client.deviceId)) continue;
          devices.push({ id: client.deviceId, name: client.name, platform: "windows" as const, lastSeenAt: new Date(SEEN_AT) });
        }
        return devices;
      },
      async markSeen(deviceId) {
        seen.add(deviceId);
      },
    },
    commandTimeoutMs,
  );
  await new Promise<void>((resolve) => http.listen(port, "127.0.0.1", resolve));
  return { ...relay, port: (http.address() as AddressInfo).port, close: () => io.close() };
}

// Тести застосунку запускають цей файл як окрему програму.
if (import.meta.main) {
  const { port } = await startRelay(Number(process.env["PORT"]), 5000);
  console.log(`Тестовий сервер: ${port}`);
}
