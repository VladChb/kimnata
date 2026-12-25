// Вимірює затримку команди й ліній дошки. Результати переносимо в docs/TESTING.md як є.
//
// npm run measure -- commands [--device "Назва"] [--count 50] [--url http://192.168.0.229:3000]
// npm run measure -- board [--drawers 3] [--url ...]
//
// Обліковий запис для вимірювань береться з .env: MEASURE_EMAIL і MEASURE_PASSWORD.
import { randomUUID } from "node:crypto";
import { parseArgs } from "node:util";
import { io, type Socket } from "socket.io-client";

const { positionals, values } = parseArgs({
  allowPositionals: true,
  options: {
    url: { type: "string", default: "http://127.0.0.1:3000" },
    count: { type: "string", default: "50" },
    device: { type: "string" },
    drawers: { type: "string", default: "3" },
  },
});
const url = values.url.replace(/\/$/, "");
const pause = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

interface Reply {
  ok: boolean;
  error?: string;
}

async function request<T>(method: string, path: string, body?: unknown, token?: string): Promise<T> {
  const headers: Record<string, string> = {};
  if (body !== undefined) headers["content-type"] = "application/json";
  if (token) headers["authorization"] = `Bearer ${token}`;
  const reply = await fetch(url + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  if (!reply.ok) throw new Error(`${method} ${path}: ${reply.status} ${await reply.text()}`);
  return (reply.status === 204 ? undefined : await reply.json()) as T;
}

// Чекає на з'єднання. Слухачі подій треба додати до виклику, бо сервер
// надсилає стан одразу після підключення.
function connect(path: string, auth: Record<string, string>, listen?: (socket: Socket) => void): Promise<Socket> {
  const socket = io(url + path, { auth, transports: ["websocket"], reconnection: false });
  listen?.(socket);
  return new Promise((resolve, reject) => {
    socket.once("connect", () => resolve(socket));
    socket.once("connect_error", reject);
  });
}

// Мінімум, медіана, 95-й процентиль і максимум у мілісекундах.
function summary(samples: number[]): string {
  if (samples.length === 0) return "вимірів немає";
  const sorted = samples.toSorted((a, b) => a - b);
  const at = (share: number) => sorted[Math.min(sorted.length - 1, Math.floor(share * sorted.length))] ?? Number.NaN;
  const ms = (value: number) => `${value.toFixed(1)} мс`;
  return `вимірів ${sorted.length}: мінімум ${ms(at(0))}, медіана ${ms(at(0.5))}, 95% ${ms(at(0.95))}, максимум ${ms(at(1))}`;
}

// Від натискання на пульті до відповіді пристрою, що команду виконано.
// Без --device сервер отримує тимчасовий пристрій, який відповідає одразу:
// так видно час самого сервера й мережі без роботи пристрою.
async function measureCommands(token: string): Promise<void> {
  const count = Number(values.count);
  let deviceId: string;
  let temporary: Socket | undefined;

  if (values.device) {
    const { devices } = await request<{ devices: { id: string; name: string }[] }>("GET", "/devices", undefined, token);
    const device = devices.find(({ name }) => name === values.device);
    if (!device) throw new Error(`Пристрою «${values.device}» немає. Є: ${devices.map(({ name }) => name).join(", ")}`);
    deviceId = device.id;
  } else {
    const { code, secret } = await request<{ code: string; secret: string }>("POST", "/pairing/start", {
      name: "Вимірювання",
      platform: "windows",
    });
    await request("POST", "/pairing/confirm", { code }, token);
    const claimed = await request<{ deviceId: string; deviceKey: string }>("POST", "/pairing/claim", { secret });
    deviceId = claimed.deviceId;
    temporary = await connect("", { deviceKey: claimed.deviceKey }, (pc) =>
      pc.on("command:execute", ({ commandId }: { commandId: string }) => pc.emit("command:result", { commandId, ok: true })),
    );
  }

  const results = new Map<string, (result: Reply) => void>();
  const controller = await connect("", { token }, (socket) =>
    socket.on("command:result", (result: Reply & { commandId: string }) => results.get(result.commandId)?.(result)),
  );
  const samples: number[] = [];
  try {
    for (let index = 0; index < count; index += 1) {
      const commandId = randomUUID();
      const finished = new Promise<Reply>((resolve) => results.set(commandId, resolve));
      const started = performance.now();
      // Віджет «немає» безпечний на кожній платформі: він лише ховає віджет.
      const accepted: Reply = await controller.timeout(5000).emitWithAck("command:execute", {
        commandId,
        deviceId,
        action: { type: "show_widget", widget: { kind: "none" } },
      });
      if (!accepted.ok) throw new Error(`Сервер не прийняв команду: ${accepted.error}`);
      const result = await finished;
      if (!result.ok) throw new Error(`Пристрій відповів помилкою: ${result.error}`);
      samples.push(performance.now() - started);
      await pause(100);
    }
  } finally {
    controller.disconnect();
    temporary?.disconnect();
    if (temporary) await request("DELETE", `/devices/${deviceId}`, undefined, token);
  }
  console.log(`Команда ${values.device ? `на «${values.device}»` : "на тимчасовий пристрій"}: ${summary(samples)}`);
}

// Кожен учасник малює лінію частинами по 5 точок раз на 50 мс, як сторінка.
// Ще один учасник лише дивиться й рахує, за скільки до нього доходить кожна частина.
// Перша точка частини кодує, хто й котру частину надіслав, тож її легко знайти.
async function measureBoard(token: string): Promise<void> {
  const drawers = Number(values.drawers);
  const parts = 40;
  const keyOf = (drawer: number, part: number): [number, number] => [20 + part * 30, 100 + drawer * 150];

  const { id: sessionId } = await request<{ id: string }>("POST", "/sessions", { activity: "board" }, token);
  const code = await new Promise<string>((resolve) => {
    void connect("", { token }, (host) =>
      host.once("session:state", ({ session }: { session: { code: string } }) => {
        host.disconnect();
        resolve(session.code);
      }),
    );
  });
  const join = async (name: string, listen?: (socket: Socket) => void) => {
    const { participantKey } = await request<{ participantKey: string }>("POST", "/sessions/join", { code, name });
    return connect("/guest", { participantKey }, listen);
  };

  const sent = new Map<string, number>();
  const delays: number[] = [];
  const watcher = await join("Глядач", (socket) =>
    socket.on("board:change", (change: { type: string; points?: [number, number][] }) => {
      const first = change.type === "points" ? change.points?.[0] : undefined;
      const started = first && sent.get(first.join(":"));
      if (started) delays.push(performance.now() - started);
    }),
  );

  let rejected = 0;
  const count = (reply: Reply) => {
    if (!reply.ok) rejected += 1;
  };
  const sockets = await Promise.all(Array.from({ length: drawers }, (_, index) => join(`Учасник ${index + 1}`)));
  await Promise.all(
    sockets.map(async (socket, drawer) => {
      socket.emit("board:stroke_start", { color: drawer % 6, size: 0, points: [[10, 100 + drawer * 150]] }, count);
      for (let part = 0; part < parts; part += 1) {
        const [x, y] = keyOf(drawer, part);
        sent.set(`${x}:${y}`, performance.now());
        const points = Array.from({ length: 5 }, (_, step) => [x + step, y]);
        socket.emit("board:stroke_points", { points }, count);
        await pause(50);
      }
      socket.emit("board:stroke_end", {}, count);
    }),
  );
  await pause(1000);

  // Новий учасник після малювання: за скільки він отримує весь малюнок.
  const joinStarted = performance.now();
  const snapshot = await new Promise<{ items: unknown[] }>((resolve) => {
    void join("Пізній", (socket) => socket.once("board:snapshot", resolve));
  });
  const snapshotMs = performance.now() - joinStarted;

  const host = await connect("", { token });
  await host.timeout(5000).emitWithAck("session:control", { sessionId, command: "close" });
  for (const socket of [host, watcher, ...sockets]) socket.disconnect();

  console.log(`Лінії, ${drawers} малюють одночасно: ${summary(delays)}`);
  console.log(`Частин надіслано ${sent.size}, дійшло ${delays.length}, сервер відхилив ${rejected}`);
  console.log(`Новий учасник отримав увесь малюнок (елементів: ${snapshot.items.length}) за ${snapshotMs.toFixed(1)} мс від входу`);
}

const mode = positionals[0];
if (mode !== "commands" && mode !== "board") {
  console.error("Вкажіть, що вимірювати: npm run measure -- commands  або  npm run measure -- board");
  process.exit(1);
}
const email = process.env["MEASURE_EMAIL"];
const password = process.env["MEASURE_PASSWORD"];
if (!email || !password) {
  console.error("Додайте в .env рядки MEASURE_EMAIL і MEASURE_PASSWORD: обліковий запис, від якого йдуть вимірювання.");
  process.exit(1);
}

console.log(`Сервер ${url}`);
const { token } = await request<{ token: string }>("POST", "/auth/login", { email, password });
try {
  if (mode === "commands") await measureCommands(token);
  else await measureBoard(token);
} finally {
  await request("POST", "/auth/logout", undefined, token);
}
process.exit(0);
