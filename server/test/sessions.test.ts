import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import type { AddressInfo } from "node:net";
import { after, afterEach, beforeEach, describe, test } from "node:test";
import { applyBoardChange, type BoardChange, type BoardItem } from "@kimnata/shared/board";
import type {
  GuestBoardState,
  GuestDrawingState,
  GuestPollState,
  GuestQuizState,
  HostBoardState,
  HostDrawingState,
  HostPollState,
  HostQuizState,
  HostState,
  GuestWordsState,
  ScreenDrawingState,
  ScreenQuizState,
} from "@kimnata/shared/sessions";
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
    activity: "quiz",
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
    const host = new Peer<HostQuizState | null>(url, { token }, (data) => (data as { session: HostQuizState | null }).session);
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
    const guest = new Peer<GuestQuizState>(`${url}/guest`, { participantKey }, (state) => state as GuestQuizState, headers);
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
    const screen = new Peer<ScreenQuizState | null>(
      url,
      { deviceKey },
      (data) => (data as { session: ScreenQuizState | null }).session,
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

  async function openPoll() {
    const token = await addOwner();
    const host = new Peer<HostPollState | null>(url, { token }, (data) => (data as { session: HostPollState | null }).session);
    peers.push(host);
    const opened = await post("/sessions", { activity: "poll" }, token);
    assert.equal(opened.statusCode, 201);
    await host.until(({ state }) => state);
    const { id, code } = host.state!;
    const start = (poll: object) => host.send("poll:start", { sessionId: id, ...poll });
    const finish = () => host.send("session:control", { sessionId: id, command: "reveal" });
    return { token, host, id, code, start, finish };
  }

  async function joinPoll(code: string, name: string) {
    const key: string = (await post("/sessions/join", { code, name })).json().participantKey;
    const connect = () => {
      const guest = new Peer<GuestPollState>(`${url}/guest`, { participantKey: key }, (state) => state as GuestPollState);
      peers.push(guest);
      return guest;
    };
    return { guest: connect(), connect };
  }

  const lunch = { text: "Що на обід?", options: ["Борщ", "Піца"] };
  const get = (path: string, token: string) =>
    app.inject({ url: path, headers: { authorization: `Bearer ${token}` } });

  test("голосування: голос переживає перезавантаження, а в базі лише кількість", async () => {
    const { token, host, id, code, start, finish } = await openPoll();
    const [olia, ivan] = [await joinPoll(code, "Оля"), await joinPoll(code, "Іван")];
    assert.deepEqual(await start(lunch), { ok: true });
    await olia.guest.until(({ state }) => state?.poll);
    assert.deepEqual(await olia.guest.send("poll:vote", { pollIndex: 0, option: 0 }), { ok: true });
    olia.guest.socket.disconnect();
    const reloaded = olia.connect();
    await reloaded.until(({ state }) => state?.poll?.vote === 0);
    await reloaded.send("poll:vote", { pollIndex: 0, option: 1 });
    await ivan.guest.send("poll:vote", { pollIndex: 0, option: 1 });

    // Незавершене голосування в минулі ігри не потрапляє.
    assert.deepEqual((await get("/sessions", token)).json().sessions, []);
    await finish();
    await host.until(({ state }) => state?.poll?.counts);
    assert.deepEqual(host.state!.poll!.counts, [0, 2]);

    const [item] = (await get("/sessions", token)).json().sessions;
    assert.deepEqual([item.id, item.activity, item.participantCount], [id, "poll", 2]);
    assert.deepEqual((await get(`/sessions/${id}/polls`, token)).json(), { polls: [{ ...lunch, counts: [0, 2] }] });
    // Підсумку з балами в голосування немає.
    assert.equal((await get(`/sessions/${id}/summary`, token)).statusCode, 404);
    assert.equal((await get(`/sessions/${id}/csv`, token)).statusCode, 404);
    const stranger = await addOwner();
    assert.equal((await get(`/sessions/${id}/polls`, stranger)).statusCode, 404);
    const answers = await db.query(
      "SELECT 1 FROM answers a JOIN participants p ON p.id = a.participant_id WHERE p.session_id = $1",
      [id],
    );
    assert.equal(answers.rowCount, 0);
  });

  test("голосування починає лише ведучий своєї кімнати й лише з правильними даними", async () => {
    const { id, code, start, host } = await openPoll();
    const { guest } = await joinPoll(code, "Оля");
    const stranger = connectHost(await addOwner());
    const foreign = await stranger.send("poll:start", { sessionId: id, ...lunch });
    assert.deepEqual(foreign, { ok: false, error: "session_not_found" });

    const invalid = { ok: false, error: "invalid_data" };
    assert.deepEqual(await start({ ...lunch, options: ["Борщ"] }), invalid);
    assert.deepEqual(await start({ ...lunch, options: ["Борщ", "борщ"] }), invalid);
    assert.deepEqual(await start({ ...lunch, text: " " }), invalid);

    let answered = false;
    guest.socket.emit("poll:start", { sessionId: id, ...lunch }, () => (answered = true));
    assert.deepEqual(await guest.send("poll:vote", { pollIndex: 0, option: -1 }), invalid);
    assert.equal(answered, false);
    assert.equal(host.state!.poll, null);
  });

  test("події вікторини й голосування не змішуються", async () => {
    const wrong = { ok: false, error: "wrong_activity" };
    const poll = await openPoll();
    const voter = await joinPoll(poll.code, "Оля");
    assert.deepEqual(await voter.guest.send("quiz:answer", { questionIndex: 0, option: 0 }), wrong);

    const room = await openRoom();
    const player = await join(room.code, "Оля");
    assert.deepEqual(await player.guest.send("poll:vote", { pollIndex: 0, option: 0 }), wrong);
    assert.deepEqual(await room.host.send("poll:start", { sessionId: room.id, ...lunch }), wrong);
  });

  // Відкриває кімнату, якій вистачає одного запиту.
  async function openSimple(body: object) {
    const token = await addOwner();
    const host = new Peer<HostState | null>(url, { token }, (data) => (data as { session: HostState | null }).session);
    peers.push(host);
    const opened = await post("/sessions", body, token);
    assert.equal(opened.statusCode, 201);
    await host.until(({ state }) => state);
    const { id, code } = host.state!;
    const control = (command: string) => host.send("session:control", { sessionId: id, command });
    return { token, host, id, code, control };
  }
  const remove = (id: string, token: string) =>
    app.inject({ method: "DELETE", url: `/sessions/${id}`, headers: { authorization: `Bearer ${token}` } });

  test("хмара слів: слова переживають перезавантаження й лишаються в минулих іграх", async () => {
    const { token, host, id, code, control } = await openSimple({ activity: "words", topic: "Настрій?" });
    const key: string = (await post("/sessions/join", { code, name: "Оля" })).json().participantKey;
    const connect = () => {
      const guest = new Peer<GuestWordsState>(`${url}/guest`, { participantKey: key }, (state) => state as GuestWordsState);
      peers.push(guest);
      return guest;
    };
    const guest = connect();
    await guest.until(({ state }) => state);
    assert.deepEqual(await guest.send("words:send", { text: " Чудовий " }), { ok: true });
    assert.deepEqual(await guest.send("words:send", { text: "зайве" }), { ok: true });
    assert.deepEqual(await guest.send("words:send", { text: "я".repeat(31) }), { ok: false, error: "invalid_data" });
    guest.socket.disconnect();
    const again = connect();
    await again.until(({ state }) => state?.myWords.length === 2);

    // Прибрати слово може лише ведучий цієї кімнати.
    const stranger = connectHost(await addOwner());
    const event = { sessionId: id, text: "зайве" };
    assert.deepEqual(await stranger.send("words:remove", event), { ok: false, error: "session_not_found" });
    assert.deepEqual(await host.send("words:remove", event), { ok: true });
    await control("reveal");

    const result = { name: "Хмара слів: Настрій?", words: [{ text: "Чудовий", count: 1 }] };
    assert.deepEqual((await get(`/sessions/${id}/words`, token)).json(), result);
    assert.equal((await get(`/sessions/${id}/words`, await addOwner())).statusCode, 404);
  });

  test("колесо: учасника вибирає сервер, а один варіант відхиляється", async () => {
    const { host, code, control } = await openSimple({ activity: "wheel", options: [] });
    assert.deepEqual(await control("next"), { ok: false, error: "not_enough_players" });
    await Promise.all([joinPoll(code, "Оля"), joinPoll(code, "Іван")]);
    await host.until(({ state }) => state?.activity === "wheel" && state.items.length === 2);
    assert.deepEqual(await control("next"), { ok: true });
    await host.until(({ state }) => state?.activity === "wheel" && state.spin);
    const owner = await addOwner();
    for (const options of [["Одне"], ["Так", "так"], Array.from({ length: 31 }, (_, i) => `${i}`)]) {
      assert.equal((await post("/sessions", { activity: "wheel", options }, owner)).statusCode, 400);
    }
  });

  test("минулу гру видаляє лише власник, і разом із нею зникають імена та відповіді", async () => {
    const { token, code, id, control } = await openRoom();
    const olia = await join(code, "Оля");
    await control("next");
    await olia.guest.until(({ state }) => state?.phase === "question");
    await olia.guest.send("quiz:answer", { questionIndex: 0, option: 0 });
    await control("reveal");
    // Відкриту кімнату видалити не можна.
    const early = await remove(id, token);
    assert.deepEqual([early.statusCode, early.json().error], [409, "session_active"]);
    await control("close");

    const participant = (await db.query("SELECT id FROM participants WHERE session_id = $1", [id])).rows[0].id;
    assert.equal((await remove(id, await addOwner())).statusCode, 404);
    assert.equal((await app.inject({ method: "DELETE", url: `/sessions/${id}` })).statusCode, 401);
    assert.equal((await get(`/sessions/${id}/summary`, token)).statusCode, 200);

    assert.equal((await remove(id, token)).statusCode, 204);
    assert.equal((await remove(id, token)).statusCode, 404);
    assert.deepEqual((await get("/sessions", token)).json().sessions, []);
    for (const [table, column, value] of [
      ["participants", "session_id", id],
      ["answers", "participant_id", participant],
    ]) {
      assert.equal((await db.query(`SELECT 1 FROM ${table} WHERE ${column} = $1`, [value])).rowCount, 0);
    }
  });

  test("погоду отримує лише пристрій", async () => {
    await app.close();
    app = buildApp({
      db,
      attemptsPerMinute: 20,
      getWeather: async (city) => ({ ok: true, weather: { city, temperature: 1, min: 0, max: 2, code: 0, ageMs: 0 } }),
    });
    await app.listen({ port: 0, host: "127.0.0.1" });
    url = `http://127.0.0.1:${(app.server.address() as AddressInfo).port}`;
    const token = await addOwner();
    const screen = await addScreen(token);
    const reply = await screen.send("weather:get", { city: "Львів" });
    assert.equal(reply.weather.city, "Львів");
    assert.deepEqual(await screen.send("weather:get", { city: "" }), { ok: false, error: "invalid_data" });
    assert.deepEqual(await screen.send("weather:get", { city: "Львів" }), { ok: false, error: "too_many_events" });
  });

  // Малюнок, який бачить з'єднання: увесь після підключення, далі зміни.
  function watchBoard(socket: Socket) {
    const board = { items: [] as BoardItem[], changes: 0 };
    socket.on("board:snapshot", ({ items }: { items: BoardItem[] }) => (board.items = items));
    socket.on("board:change", (change: BoardChange) => {
      applyBoardChange(board.items, change);
      board.changes++;
    });
    return board;
  }

  async function openBoard() {
    const token = await addOwner();
    const host = new Peer<HostBoardState | null>(url, { token }, (data) => (data as { session: HostBoardState | null }).session);
    peers.push(host);
    const board = watchBoard(host.socket);
    assert.equal((await post("/sessions", { activity: "board" }, token)).statusCode, 201);
    await host.until(({ state }) => state);
    return { token, host, board, code: host.state!.code };
  }

  async function joinBoard(code: string, name: string) {
    const { participantKey } = (await post("/sessions/join", { code, name })).json();
    const guest = new Peer<GuestBoardState>(`${url}/guest`, { participantKey }, (state) => state as GuestBoardState);
    peers.push(guest);
    const board = watchBoard(guest.socket);
    await guest.until(({ state }) => state);
    return { guest, board };
  }

  // Дочекатися, доки всі з'єднання отримають однакову кількість змін.
  async function settle(...boards: { changes: number }[]) {
    for (let attempt = 0; attempt < 50; attempt++) {
      if (new Set(boards.map(({ changes }) => changes)).size === 1) return;
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
  }

  test("дошка: троє малюють одночасно, пізній учасник бачить усе, а скасування чіпає лише своє", async () => {
    const { host, board, code } = await openBoard();
    const [olia, ivan, petro] = await Promise.all([joinBoard(code, "Оля"), joinBoard(code, "Іван"), joinBoard(code, "Петро")]);
    const ok = { ok: true };
    // Усі троє й ведучий малюють водночас, частинами.
    const draw = async (peer: Peer<unknown>, color: number, y: number) => {
      assert.deepEqual(await peer.send("board:stroke_start", { color, size: 0, points: [[0, y]] }), ok);
      for (let x = 10; x <= 50; x += 10) assert.deepEqual(await peer.send("board:stroke_points", { points: [[x, y]] }), ok);
      assert.deepEqual(await peer.send("board:stroke_end", {}), ok);
    };
    await Promise.all([draw(olia.guest, 1, 100), draw(ivan.guest, 2, 200), draw(petro.guest, 3, 300), draw(host, 0, 400)]);
    assert.deepEqual(await petro.guest.send("board:note", { color: 4, point: [800, 450], text: " План " }), ok);
    await settle(board, olia.board, ivan.board, petro.board);
    assert.equal(board.items.length, 5);
    for (const peer of [olia, ivan, petro]) assert.deepEqual(peer.board.items, board.items);
    assert.ok(board.items.every((item) => item.kind === "note" || item.points.length === 6));

    // Пізній учасник і перезавантажена сторінка отримують увесь малюнок.
    const late = await joinBoard(code, "Марта");
    await late.guest.until(() => late.board.items.length === 5);
    assert.deepEqual(late.board.items, board.items);

    assert.deepEqual(await ivan.guest.send("board:undo", {}), ok);
    assert.deepEqual(await host.send("board:undo", {}), ok);
    await late.guest.until(() => late.board.items.length === 3);
    assert.deepEqual(
      late.board.items.map((item) => item.color),
      [1, 3, 4],
    );
    assert.deepEqual(await ivan.guest.send("board:undo", {}), { ok: false, error: "nothing_to_undo" });

    // Очистити може лише ведучий.
    let answered = false;
    olia.guest.socket.emit("board:clear", {}, () => (answered = true));
    assert.deepEqual(await host.send("board:clear", {}), ok);
    await late.guest.until(() => late.board.items.length === 0);
    assert.equal(answered, false);
  });

  test("дошка: неправильні дані й зайві події відхиляються, а чужа кімната недоступна", async () => {
    const { token, host, board, code } = await openBoard();
    const { guest } = await joinBoard(code, "Оля");
    const invalid = { ok: false, error: "invalid_data" };
    for (const wrong of [
      { color: 6, size: 0, points: [[0, 0]] },
      { color: 0, size: 3, points: [[0, 0]] },
      { color: 0, size: 0, points: [[1601, 0]] },
      { color: 0, size: 0, points: [[0.5, 0]] },
      { color: 0, size: 0, points: [] },
      { color: 0, size: 0, points: [[0, 0]], author: "host" },
    ]) {
      assert.deepEqual(await guest.send("board:stroke_start", wrong), invalid);
    }
    assert.deepEqual(await guest.send("board:note", { color: 0, point: [0, 0], text: "a\nb" }), invalid);
    assert.deepEqual(await guest.send("board:note", { color: 0, point: [0, 0], text: "x".repeat(101) }), invalid);

    // Великий екран лише показує дошку, малювати з нього не можна.
    const screen = await addScreen(token);
    const screenBoard = watchBoard(screen.socket);
    let screenAnswered = false;
    screen.socket.emit("board:stroke_start", { color: 0, size: 0, points: [[0, 0]] }, () => (screenAnswered = true));
    await host.send("board:note", { color: 0, point: [0, 0], text: "Від ведучого" });
    await settle(board, screenBoard);
    assert.equal(screenAnswered, false);
    assert.deepEqual(screenBoard.items, board.items);

    // Понад 40 подій за секунду сервер відкидає.
    const replies = await Promise.all(Array.from({ length: 45 }, () => guest.send("board:undo", {})));
    assert.ok(replies.some((reply) => reply.error === "too_many_events"));

    // Інший власник не бачить чужої дошки й не малює на ній.
    const stranger = connectHost(await addOwner());
    const strangerBoard = watchBoard(stranger.socket);
    assert.deepEqual(await stranger.send("board:clear", {}), { ok: false, error: "wrong_activity" });
    assert.deepEqual(strangerBoard.items, []);
    assert.equal(board.items.length, 1);
  });

  test("події дошки не діють у вікторині й голосуванні", async () => {
    const wrong = { ok: false, error: "wrong_activity" };
    const poll = await openPoll();
    const voter = await joinPoll(poll.code, "Оля");
    assert.deepEqual(await voter.guest.send("board:undo", {}), wrong);
    assert.deepEqual(await poll.host.send("board:clear", {}), wrong);

    const { code } = await openBoard();
    const { guest } = await joinBoard(code, "Оля");
    assert.deepEqual(await guest.send("poll:vote", { pollIndex: 0, option: 0 }), wrong);
  });

  async function openDrawing() {
    const token = await addOwner();
    const host = new Peer<HostDrawingState | null>(url, { token }, (data) => (data as { session: HostDrawingState | null }).session);
    peers.push(host);
    const board = watchBoard(host.socket);
    assert.equal((await post("/sessions", { activity: "drawing", laps: 1 }, token)).statusCode, 201);
    await host.until(({ state }) => state);
    const { id, code } = host.state!;
    const control = (command: string) => host.send("session:control", { sessionId: id, command });
    return { token, host, board, id, code, control };
  }

  async function joinDrawing(code: string, name: string) {
    const { participantKey } = (await post("/sessions/join", { code, name })).json();
    const connect = () => {
      const guest = new Peer<GuestDrawingState>(`${url}/guest`, { participantKey }, (state) => state as GuestDrawingState);
      peers.push(guest);
      return { guest, board: watchBoard(guest.socket) };
    };
    const first = connect();
    await first.guest.until(({ state }) => state);
    return { ...first, connect };
  }

  test("«Вгадай малюнок»: слово бачить лише той, хто малює, а бали потрапляють у базу", async () => {
    const { token, host, board, id, code, control } = await openDrawing();
    const olia = await joinDrawing(code, "Оля");
    assert.deepEqual(await control("next"), { ok: false, error: "not_enough_players" });
    const [ivan, petro] = await Promise.all([joinDrawing(code, "Іван"), joinDrawing(code, "Петро")]);
    const screen = await addScreen(token);
    const screenBoard = watchBoard(screen.socket);
    await host.until(({ state }) => state?.participants.filter(({ online }) => online).length === 3);
    assert.deepEqual(await control("next"), { ok: true });

    // Малює Оля. Слово є лише в її стані.
    await olia.guest.until(({ state }) => state?.round?.word);
    const word = olia.guest.state!.round!.word!;
    await ivan.guest.until(({ state }) => state?.phase === "drawing");
    await screen.until(({ state }) => (state as ScreenDrawingState | null)?.phase === "drawing");
    for (const seen of [host.state, ivan.guest.state, petro.guest.state, screen.state]) {
      assert.equal(JSON.stringify(seen).includes(word), false);
    }

    // Малювати може лише Оля. Ведучий, Іван і нотатки — ні.
    const ok = { ok: true };
    const forbidden = { ok: false, error: "forbidden" };
    assert.deepEqual(await olia.guest.send("board:stroke_start", { color: 1, size: 1, points: [[10, 10]] }), ok);
    assert.deepEqual(await olia.guest.send("board:stroke_points", { points: [[20, 20]] }), ok);
    assert.deepEqual(await olia.guest.send("board:stroke_end", {}), ok);
    assert.deepEqual(await ivan.guest.send("board:stroke_start", { color: 1, size: 1, points: [[0, 0]] }), forbidden);
    assert.deepEqual(await host.send("board:stroke_start", { color: 1, size: 1, points: [[0, 0]] }), forbidden);
    assert.deepEqual(await olia.guest.send("board:note", { color: 0, point: [0, 0], text: word }), forbidden);
    assert.deepEqual(await host.send("board:clear", {}), { ok: false, error: "wrong_activity" });
    await settle(board, olia.board, ivan.board, petro.board, screenBoard);
    for (const seen of [board, ivan.board, petro.board, screenBoard]) assert.equal(seen.items.length, 1);

    // Пізніше перезавантаження бачить малюнок.
    const reloaded = petro.connect();
    await reloaded.guest.until(() => reloaded.board.items.length === 1);

    assert.deepEqual(await ivan.guest.send("drawing:guess", { roundIndex: 0, text: "не те" }), {
      ok: false,
      error: "wrong_guess",
    });
    assert.deepEqual(await ivan.guest.send("drawing:guess", { roundIndex: 0, text: word.toUpperCase() }), ok);
    assert.deepEqual(await petro.guest.send("drawing:guess", { roundIndex: 0, text: word }), ok);
    // Вгадали всі, тому слово відкривається для всіх.
    await host.until(({ state }) => state?.phase === "reveal");
    assert.equal(host.state!.round!.word, word);
    await ivan.guest.until(({ state }) => state?.round?.word === word);

    // Наступний раунд починається з чистої дошки.
    assert.deepEqual(await control("next"), ok);
    await ivan.guest.until(({ state }) => state?.round?.isDrawer);
    await settle(board, ivan.board);
    assert.equal(ivan.board.items.length, 0);

    await control("reveal");
    const result = (await get(`/sessions/${id}/drawing`, token)).json();
    assert.deepEqual(result.rounds, [
      { drawer: "Оля", word, guessedCount: 2 },
      { drawer: "Іван", word: result.rounds[1].word, guessedCount: 0 },
    ]);
    // Хто вгадав швидко, отримав майже 100, а Оля — по 25 за кожного, хто вгадав.
    const scores = Object.fromEntries(result.participants.map(({ name, score }: { name: string; score: number }) => [name, score]));
    assert.equal(scores["Оля"], 50);
    assert.ok(scores["Іван"] >= 99 && scores["Петро"] >= 99);
    assert.equal(result.participants.at(-1).name, "Оля");
    const [item] = (await get("/sessions", token)).json().sessions;
    assert.deepEqual([item.id, item.activity, item.name], [id, "drawing", "Вгадай малюнок"]);
    // Чужий власник результатів не бачить.
    assert.equal((await get(`/sessions/${id}/drawing`, await addOwner())).statusCode, 404);
    assert.equal((await get(`/sessions/${id}/summary`, token)).statusCode, 404);
  });

  test("здогадки приймаються лише в грі й лише з правильними даними", async () => {
    const wrong = { ok: false, error: "wrong_activity" };
    const { code } = await openBoard();
    const { guest } = await joinBoard(code, "Оля");
    assert.deepEqual(await guest.send("drawing:guess", { roundIndex: 0, text: "кіт" }), wrong);

    const game = await openDrawing();
    const player = await joinDrawing(game.code, "Оля");
    const invalid = { ok: false, error: "invalid_data" };
    assert.deepEqual(await player.guest.send("drawing:guess", { roundIndex: 0, text: " " }), invalid);
    assert.deepEqual(await player.guest.send("drawing:guess", { roundIndex: 0, text: "x".repeat(41) }), invalid);
    assert.deepEqual(await player.guest.send("drawing:guess", { roundIndex: 0, text: "кіт" }), {
      ok: false,
      error: "question_closed",
    });
    assert.deepEqual(await player.guest.send("quiz:answer", { questionIndex: 0, option: 0 }), wrong);
    assert.equal((await post("/sessions", { activity: "drawing", laps: 3 }, game.token)).statusCode, 400);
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

  test("браузер підключається лише зі сторінки нашого сервера", async () => {
    const { token, code } = await openRoom();
    const { key } = await join(code, "Оля");
    const page = connectGuest(key, { Origin: url });
    await page.until(({ state }) => state);

    const foreign = connectGuest(key, { Origin: "https://evil.example" });
    await foreign.until(({ error }) => error);
    // Застосунок для браузера з нашого сервера працює як пульт.
    const remote = new Peer(url, { token }, (data) => data, { Origin: url });
    peers.push(remote);
    await remote.until(({ state }) => state);
    // Той самий токен із чужого сайту не діє.
    const stolen = new Peer(url, { token }, () => undefined, { Origin: "https://evil.example" });
    peers.push(stolen);
    await stolen.until(({ error }) => error);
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
