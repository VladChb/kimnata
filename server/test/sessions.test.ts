import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import type { AddressInfo } from "node:net";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import type { GuestState, HostState, ScreenState } from "@kimnata/shared/sessions";
import { io, type Socket } from "socket.io-client";
import { buildApp } from "../src/app.ts";
import { createPool } from "../src/db.ts";
import { createCsv } from "../src/session-results.ts";

const connectionString = process.env["DATABASE_URL"];
const skip = connectionString ? false : "немає DATABASE_URL: створіть .env і запустіть базу";

// З'єднання, яке пам'ятає останній отриманий стан.
class Peer<T> {
  readonly socket: Socket;
  state: T | undefined;
  closed = false;
  error: string | undefined;
  #waiting: (() => void)[] = [];

  constructor(url: string, auth: object, pick: (data: unknown) => T, headers: Record<string, string> = {}) {
    this.socket = io(url, {
      transports: ["websocket"],
      forceNew: true,
      reconnection: false,
      auth,
      extraHeaders: headers,
    });
    const update = (change: () => void) => {
      change();
      for (const check of this.#waiting) check();
    };
    for (const event of ["session:state", "session:screen"]) {
      this.socket.on(event, (data: unknown) => update(() => (this.state = pick(data))));
    }
    this.socket.on("session:closed", () => update(() => (this.closed = true)));
    this.socket.on("connect_error", (error) => update(() => (this.error = error.message)));
  }

  until(condition: (peer: this) => unknown): Promise<void> {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(`не дочекалися: ${condition}`)), 3000);
      const check = () => {
        if (!condition(this)) return;
        clearTimeout(timer);
        resolve();
      };
      this.#waiting.push(check);
      check();
    });
  }

  send(event: string, data: object) {
    return this.socket.timeout(2000).emitWithAck(event, data);
  }
}

describe("кімната наживо", { skip }, () => {
  const db = createPool(connectionString ?? "postgres://unused");
  let app: ReturnType<typeof buildApp>;
  let peers: { socket: Socket }[];
  let emails: string[];
  let url: string;

  beforeEach(async () => {
    peers = [];
    emails = [];
    app = buildApp({ db, attemptsPerMinute: 20 });
    await app.listen({ port: 0, host: "127.0.0.1" });
    url = `http://127.0.0.1:${(app.server.address() as AddressInfo).port}`;
  });
  afterEach(async () => {
    for (const { socket } of peers) socket.disconnect();
    await app.close();
    await db.query("DELETE FROM users WHERE email = ANY($1)", [emails]);
  });
  after(() => db.end());

  function post(path: string, payload: object, token?: string) {
    return app.inject({
      method: "POST",
      url: path,
      payload,
      headers: token ? { authorization: `Bearer ${token}` } : {},
    });
  }

  const quiz = {
    name: "Розминка",
    category: "other",
    questions: [
      { text: "2 + 2?", options: ["4", "5"], correctOption: 0, explanation: "Секрет" },
      { text: "3 + 3?", options: ["5", "6"], correctOption: 1, explanation: "" },
    ],
  };
  const settings = {
    questionCount: 50,
    secondsPerQuestion: 60,
    shuffleQuestions: false,
    shuffleOptions: false,
    showNames: true,
  };

  async function addOwner(): Promise<string> {
    const email = `sessions-test-${randomUUID()}@example.com`;
    emails.push(email);
    return (await post("/auth/register", { email, password: "correct horse" })).json().token;
  }

  async function addQuiz(token: string): Promise<string> {
    return (await post("/quizzes", quiz, token)).json().id;
  }

  function connectHost(token: string) {
    const host = new Peer<HostState | null>(url, { token }, (data) => (data as { session: HostState | null }).session);
    peers.push(host);
    return host;
  }

  async function openRoom() {
    const token = await addOwner();
    const quizId = await addQuiz(token);
    const host = connectHost(token);
    await host.until(({ state }) => state === null);
    const opened = await post("/sessions", { quizId, ...settings }, token);
    assert.equal(opened.statusCode, 201);
    await host.until(({ state }) => state);
    const { id, code } = host.state!;
    assert.equal(opened.json().id, id);
    const control = (command: string) => host.send("session:control", { sessionId: id, command });
    return { token, quizId, host, id, code, control };
  }

  function connectGuest(participantKey: string, headers: Record<string, string> = {}) {
    const guest = new Peer<GuestState>(`${url}/guest`, { participantKey }, (state) => state as GuestState, headers);
    peers.push(guest);
    return guest;
  }

  async function join(code: string, name: string) {
    const reply = await post("/sessions/join", { code, name });
    assert.equal(reply.statusCode, 201);
    const key: string = reply.json().participantKey;
    const guest = connectGuest(key);
    await guest.until(({ state }) => state);
    return { key, guest };
  }

  test("троє проходять вікторину, а перезавантаження не губить бали", async () => {
    const { host, code, control, id } = await openRoom();
    const [olia, ivan, petro] = await Promise.all([join(code, "Оля"), join(code, " Іван "), join(code, "Петро")]);
    await host.until(({ state }) => state?.participants.filter(({ online }) => online).length === 3);

    assert.deepEqual(await control("next"), { ok: true });
    await olia.guest.until(({ state }) => state?.phase === "question");
    assert.doesNotMatch(JSON.stringify(olia.guest.state), /correctOption|Секрет/);
    assert.deepEqual(await olia.guest.send("quiz:answer", { questionIndex: 0, option: 0 }), { ok: true });
    await host.until(({ state }) => state?.question?.counts[0] === 1);

    // Оля перезавантажує сторінку посеред питання.
    olia.guest.socket.disconnect();
    await host.until(({ state }) => state?.participants.some(({ online }) => !online));
    const reloaded = connectGuest(olia.key);
    await reloaded.until(({ state }) => state?.question?.answer === 0);
    assert.deepEqual(await reloaded.send("quiz:answer", { questionIndex: 0, option: 1 }), {
      ok: false,
      error: "already_answered",
    });

    await ivan.guest.send("quiz:answer", { questionIndex: 0, option: 1 });
    await petro.guest.send("quiz:answer", { questionIndex: 0, option: 0 });
    await reloaded.until(({ state }) => state?.phase === "reveal");
    const score = reloaded.state!.score;
    assert.ok(score > 900 && score <= 1000);
    assert.equal(reloaded.state!.question?.result?.explanation, "Секрет");

    // І ще раз між питаннями.
    reloaded.socket.disconnect();
    const again = connectGuest(olia.key);
    await again.until(({ state }) => state);
    assert.equal(again.state!.score, score);

    await control("next");
    await control("reveal");
    await control("next");
    await again.until(({ state }) => state?.phase === "finished");
    assert.equal(again.state!.place, 1);
    assert.deepEqual(await control("close"), { ok: true });
    await again.until(({ closed }) => closed);
    await host.until(({ state }) => state === null);

    // Результати лишилися в базі.
    await app.close();
    const result = await db.query(
      `SELECT p.name, p.score, count(a.*)::int AS answers, s.closed_at IS NOT NULL AS closed
       FROM sessions s JOIN participants p ON p.session_id = s.id LEFT JOIN answers a ON a.participant_id = p.id
       WHERE s.id = $1 GROUP BY s.id, p.id ORDER BY p.name`,
      [id],
    );
    assert.equal(result.rowCount, 3);
    assert.deepEqual(
      result.rows.find(({ name }) => name === "Оля"),
      { name: "Оля", score, answers: 1, closed: true },
    );
    assert.equal(result.rows.find(({ name }) => name === "Іван").score, 0);
  });

  test("ключ учасника не дає доступу до пристроїв, а токен до каналу учасника", async () => {
    const { token, code, id, host } = await openRoom();
    const { key, guest } = await join(code, "Оля");

    // Основний канал цього ключа не знає.
    const intruder = new Peer(url, { participantKey: key }, () => undefined);
    peers.push(intruder);
    await intruder.until(({ error }) => error === "unauthorized");
    const wrong = new Peer(`${url}/guest`, { token }, () => undefined);
    peers.push(wrong);
    await wrong.until(({ error }) => error === "unauthorized");

    // Подій ведучого й пристроїв у каналі /guest немає, тому відповіді не буде.
    let answered = false;
    guest.socket.emit("session:control", { sessionId: id, command: "next" }, () => (answered = true));
    guest.socket.emit("command:execute", {}, () => (answered = true));
    // Сервер обробляє події по черзі, тож ці дві він уже отримав.
    const reply = await guest.send("quiz:answer", { questionIndex: 0, option: 0 });
    assert.deepEqual(reply, { ok: false, error: "question_closed" });
    assert.equal(answered, false);
    assert.equal(host.state?.phase, "lobby");
  });

  test("чужий ведучий не може керувати кімнатою чи побачити її", async () => {
    const { id, host } = await openRoom();
    const stranger = connectHost(await addOwner());
    await stranger.until(({ state }) => state === null);
    const command = { sessionId: id, command: "close" };
    assert.deepEqual(await stranger.send("session:control", command), { ok: false, error: "session_not_found" });
    assert.ok(host.state);
    assert.equal(stranger.state, null);
  });

  test("чужу вікторину провести не можна, а неправильні дані відхиляються", async () => {
    const owner = await addOwner();
    const quizId = await addQuiz(owner);
    const stranger = await addOwner();
    const foreign = await post("/sessions", { quizId, ...settings }, stranger);
    assert.deepEqual([foreign.statusCode, foreign.json().error], [404, "quiz_not_found"]);
    assert.equal((await post("/sessions", { quizId, ...settings })).statusCode, 401);
    const bad = { quizId, ...settings, secondsPerQuestion: 4 };
    assert.equal((await post("/sessions", bad, owner)).statusCode, 400);
  });

  test("ведучий має одну кімнату, а після підсумку може відкрити нову", async () => {
    const { token, quizId, host, id, control } = await openRoom();
    const open = () => post("/sessions", { quizId, ...settings }, token);
    assert.equal((await open()).json().error, "session_active");
    for (const command of ["next", "reveal", "next", "reveal", "next"]) await control(command);
    await host.until(({ state }) => state?.phase === "finished");
    assert.equal((await open()).statusCode, 201);
    await host.until(({ state }) => state && state.id !== id);
  });

  test("ведучий після перепідключення бачить поточний стан", async () => {
    const { token, code, control, host, id } = await openRoom();
    await join(code, "Оля");
    await control("next");
    host.socket.disconnect();
    const again = connectHost(token);
    await again.until(({ state }) => state);
    assert.equal(again.state!.id, id);
    assert.equal(again.state!.phase, "question");
    assert.equal(again.state!.question?.correctOption, 0);
  });

  test("вхід: зайняте ім'я, неправильний код і неправильні дані", async () => {
    const { code, control } = await openRoom();
    await join(code, "Оля");
    const attempt = async (data: object) => {
      const reply = await post("/sessions/join", data);
      return [reply.statusCode, reply.json().error];
    };
    assert.deepEqual(await attempt({ code, name: "оля " }), [409, "name_taken"]);
    const other = code === "000000" ? "000001" : "000000";
    assert.deepEqual(await attempt({ code: other, name: "Іван" }), [404, "session_not_found"]);
    for (const data of [
      { code, name: " " },
      { code, name: "я".repeat(21) },
      { code, name: "Оля\nІван" },
      { code: "12345", name: "Іван" },
      { code, name: "Іван", score: 1000 },
    ]) {
      assert.deepEqual(await attempt(data), [400, "invalid_data"]);
    }
    await control("close");
    assert.deepEqual(await attempt({ code, name: "Іван" }), [404, "session_not_found"]);
  });

  async function addScreen(token: string) {
    const { code, secret } = (await post("/pairing/start", { name: "Екран", platform: "windows" })).json();
    await post("/pairing/confirm", { code }, token);
    const { deviceKey } = (await post("/pairing/claim", { secret })).json();
    const screen = new Peer<ScreenState | null>(
      url,
      { deviceKey },
      (data) => (data as { session: ScreenState | null }).session,
    );
    peers.push(screen);
    return screen;
  }

  test("великий екран отримує кімнату лише свого власника й не керує нею", async () => {
    const { token, code, id, control } = await openRoom();
    const screen = await addScreen(token);
    await screen.until(({ state }) => state?.code === code);
    const foreign = await addScreen(await addOwner());
    await foreign.until(({ state }) => state === null);

    await join(code, "Оля");
    await control("next");
    await screen.until(({ state }) => state?.phase === "question");
    assert.doesNotMatch(JSON.stringify(screen.state), /correctOption|Секрет/);
    const command = { sessionId: id, command: "next" };
    assert.deepEqual(await screen.send("session:control", command), { ok: false, error: "forbidden" });
    assert.equal(foreign.state, null);
    await control("close");
    await screen.until(({ state }) => state === null);
  });

  test("підсумок бачить лише власник, а непоставлених питань у ньому немає", async () => {
    const { token, code, id, control } = await openRoom();
    const olia = await join(code, "Оля");
    await join(code, '=1+1;"х"');
    await control("next");
    await olia.guest.until(({ state }) => state?.phase === "question");
    await olia.guest.send("quiz:answer", { questionIndex: 0, option: 0 });
    await control("reveal");
    await control("close");

    const get = (path: string, token?: string) =>
      app.inject({ url: path, headers: token ? { authorization: `Bearer ${token}` } : {} });
    const summary = (await get(`/sessions/${id}/summary`, token)).json();
    assert.deepEqual(summary.questions, [{ text: "2 + 2?", correctAnswer: "4", correctCount: 1 }]);
    assert.deepEqual(summary.participants.map(({ place }: { place: number }) => place), [1, 2]);
    const { sessions } = (await get("/sessions", token)).json();
    assert.deepEqual([sessions.length, sessions[0].id, sessions[0].participantCount], [1, id, 2]);

    const csv = await get(`/sessions/${id}/csv`, token);
    assert.match(String(csv.headers["content-type"]), /^text\/csv/);
    const lines = csv.body.split("\r\n");
    assert.equal(lines[0], `\uFEFF"Місце";"Ім'я";"Бали";"Правильних";"1. 2 + 2?"`);
    // Ім'я лишається однією коміркою й не стає формулою.
    assert.equal(lines[2], `2;"'=1+1;""х""";0;0;""`);

    const stranger = await addOwner();
    for (const path of ["summary", "csv"]) {
      assert.equal((await get(`/sessions/${id}/${path}`, stranger)).statusCode, 404);
      assert.equal((await get(`/sessions/${id}/${path}`)).statusCode, 401);
    }
    assert.deepEqual((await get("/sessions", stranger)).json(), { sessions: [] });
  });

  test("CSV показує відповіді та однакові місця", () => {
    const csv = createCsv({
      id: "",
      name: "",
      createdAt: new Date(),
      questions: quiz.questions,
      participants: [
        { name: "Оля", score: 900, answers: [0, 0] },
        { name: "Іван", score: 900, answers: [null, 1] },
      ],
    });
    assert.deepEqual(csv.split("\r\n").slice(1), [
      '1;"Оля";900;1;"4";"5"',
      '1;"Іван";900;1;"";"6"',
      '"";"Правильна відповідь";"";"";"4";"6"',
      "",
    ]);
  });

  test("коди не можна перебирати швидко", async () => {
    const replies = [];
    for (let i = 0; i < 61; i++) replies.push(await post("/sessions/join", { code: "bad", name: "Оля" }));
    assert.equal(replies.at(-2)?.statusCode, 400);
    assert.equal(replies.at(-1)?.statusCode, 429);
  });

  test("браузер може підключитися лише до /guest і лише з нашої сторінки", async () => {
    const { token, code } = await openRoom();
    const { key } = await join(code, "Оля");
    const page = connectGuest(key, { Origin: url });
    await page.until(({ state }) => state);

    const foreign = connectGuest(key, { Origin: "https://evil.example" });
    await foreign.until(({ error }) => error);
    // Навіть із правильним токеном основний канал браузеру недоступний.
    const remote = new Peer(url, { token }, () => undefined, { Origin: url });
    peers.push(remote);
    await remote.until(({ error }) => error === "unauthorized");
  });

  test("ключ після закриття кімнати не діє", async () => {
    const { code, control } = await openRoom();
    const { key, guest } = await join(code, "Оля");
    await control("close");
    await guest.until(({ closed }) => closed);
    const late = connectGuest(key);
    await late.until(({ error }) => error === "unauthorized");
  });
});
