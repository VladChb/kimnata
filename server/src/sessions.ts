import { randomInt, randomUUID } from "node:crypto";
import {
  answerSchema,
  controlSchema,
  guestAuthSchema,
  joinSchema,
  openSessionSchema,
  type JoinReply,
  type OpenSessionInput,
  type SessionReply,
} from "@kimnata/shared/sessions";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { findUser } from "./auth.ts";
import { withTransaction } from "./db.ts";
import { fail, limitPerMinute } from "./http.ts";
import { prepareQuestions, QuizRoom, type SavedAnswer } from "./quiz-room.ts";
import { listQuizzes } from "./quizzes.ts";
import { controllersOf, type RelayServer } from "./relay.ts";
import { createSecret, hashSecret } from "./secrets.ts";

// Забуту кімнату сервер закриває сам.
const MAX_AGE_MS = 6 * 60 * 60 * 1000;

interface Member {
  room: QuizRoom;
  participantId: string;
}

// Усі пристрої власника: будь-який із них може бути великим екраном.
const screensOf = (userId: string) => `screens:${userId}`;
const participantRoom = (participantId: string) => `participant:${participantId}`;

export type Sessions = ReturnType<typeof createSessions>;

// Кімнати, відкриті зараз. Поки гра триває, її стан є лише в пам'яті сервера.
export function createSessions(io: RelayServer, db: pg.Pool) {
  // Учасники мають окремий канал, у якому подій пристроїв просто немає.
  const guests = io.of("/guest");
  // Ключ: номер кімнати.
  const rooms = new Map<string, { room: QuizRoom; expiry: NodeJS.Timeout }>();
  // Ключ: хеш ключа учасника.
  const members = new Map<string, Member>();

  const list = () => [...rooms.values()].map(({ room }) => room);
  const findByUser = (userId: string) => list().find((room) => room.info.userId === userId);
  const findByCode = (code: string) => list().find((room) => room.info.code === code);

  // Записи в базу йдуть по черзі. Збій бази не має зупиняти гру.
  let queue = Promise.resolve();
  function save(work: () => Promise<unknown>): void {
    queue = queue
      .then(async () => void (await work()))
      .catch((error: unknown) => console.error("Не вдалося записати результати кімнати:", error));
  }

  function saveAnswers(sessionId: string, questionIndex: number, answers: SavedAnswer[]): Promise<void> {
    return withTransaction(db, async (client) => {
      await client.query("UPDATE sessions SET asked_count = $1 WHERE id = $2", [questionIndex + 1, sessionId]);
      for (const { participantId, option, points, elapsedMs, score } of answers) {
        await client.query(
          `INSERT INTO answers (participant_id, question_index, option, points, elapsed_ms)
           VALUES ($1, $2, $3, $4, $5)`,
          [participantId, questionIndex, option, points, elapsedMs],
        );
        await client.query("UPDATE participants SET score = $1 WHERE id = $2", [score, participantId]);
      }
    });
  }

  function sendToHost(room: QuizRoom): void {
    const { userId } = room.info;
    io.to(controllersOf(userId)).emit("session:state", { session: room.hostState() });
    io.to(screensOf(userId)).emit("session:screen", { session: room.screenState() });
  }

  function sendToGuests(room: QuizRoom, onlyId?: string): void {
    for (const member of members.values()) {
      if (member.room !== room || (onlyId && member.participantId !== onlyId)) continue;
      // Кожен отримує власний стан: свої бали, місце й відповідь.
      guests.to(participantRoom(member.participantId)).emit("session:state", room.guestState(member.participantId));
    }
  }

  function createCode(): string {
    for (;;) {
      const code = String(randomInt(1_000_000)).padStart(6, "0");
      if (!findByCode(code)) return code;
    }
  }

  function close(room: QuizRoom): void {
    const entry = rooms.get(room.info.id);
    if (!entry) return;
    room.stop();
    clearTimeout(entry.expiry);
    rooms.delete(room.info.id);
    for (const [keyHash, member] of members) {
      if (member.room !== room) continue;
      // Ключ перестає діяти разом із кімнатою.
      members.delete(keyHash);
      guests.to(participantRoom(member.participantId)).emit("session:closed");
      guests.in(participantRoom(member.participantId)).disconnectSockets();
    }
    io.to(controllersOf(room.info.userId)).emit("session:state", { session: null });
    io.to(screensOf(room.info.userId)).emit("session:screen", { session: null });
    save(() => db.query("UPDATE sessions SET closed_at = now() WHERE id = $1", [room.info.id]));
  }

  const findMember = (auth: unknown): Member | undefined => {
    const data = guestAuthSchema.safeParse(auth);
    return data.success ? members.get(hashSecret(data.data.participantKey)) : undefined;
  };

  guests.use((socket, next) => {
    next(findMember(socket.handshake.auth) ? undefined : new Error("unauthorized"));
  });

  guests.on("connection", (socket) => {
    const member = findMember(socket.handshake.auth);
    // Кімнату могли закрити саме під час підключення.
    if (!member) return void socket.disconnect();
    const { room, participantId } = member;

    void socket.join(participantRoom(participantId));
    // Надсилає повний стан і цій вкладці, тому перезавантаження нічого не губить.
    room.connected(participantId);
    socket.on("disconnect", () => room.disconnected(participantId));

    socket.on("quiz:answer", (data: unknown, ack: unknown) => {
      const answer = answerSchema.safeParse(data);
      const reply: SessionReply = answer.success
        ? room.answer(participantId, answer.data.questionIndex, answer.data.option)
        : { ok: false, error: "invalid_data" };
      if (typeof ack === "function") ack(reply);
    });
  });

  io.on("connection", (socket) => {
    const { client } = socket.data;

    function control(data: unknown): SessionReply {
      if (client.role !== "controller") return { ok: false, error: "forbidden" };
      const event = controlSchema.safeParse(data);
      if (!event.success) return { ok: false, error: "invalid_data" };
      const room = rooms.get(event.data.sessionId)?.room;
      // Про чужу кімнату відповідаємо так само, як про неіснуючу.
      if (room?.info.userId !== client.userId) return { ok: false, error: "session_not_found" };
      if (event.data.command !== "close") return room.control(event.data.command);
      close(room);
      return { ok: true };
    }

    socket.on("session:control", (data: unknown, ack: unknown) => {
      const reply = control(data);
      if (typeof ack === "function") ack(reply);
    });

    const room = findByUser(client.userId);
    if (client.role === "pc") {
      void socket.join(screensOf(client.userId));
      socket.emit("session:screen", { session: room?.screenState() ?? null });
      return;
    }
    // null теж важливий: кімната могла закритися, поки зв'язку не було.
    socket.emit("session:state", { session: room?.hostState() ?? null });
  });

  return {
    // Повертає номер кімнати або код помилки.
    async open(
      userId: string,
      input: OpenSessionInput,
    ): Promise<{ id: string } | { error: "quiz_not_found" | "session_active" }> {
      const [quiz] = await listQuizzes(db, userId, input.quizId);
      if (!quiz) return { error: "quiz_not_found" };
      const previous = findByUser(userId);
      if (previous && previous.phase !== "finished") return { error: "session_active" };
      if (previous) close(previous);

      const { secondsPerQuestion, showNames } = input;
      const id = randomUUID();
      const room: QuizRoom = new QuizRoom(
        { id, code: createCode(), userId, quizName: quiz.name, secondsPerQuestion, showNames },
        prepareQuestions(quiz.questions, input),
        {
          changed: (participantId) => {
            // Закрита кімната ще втрачає з'єднання учасників, але показувати її не треба.
            if (!rooms.has(id)) return;
            sendToHost(room);
            sendToGuests(room, participantId);
          },
          revealed: (index, answers) => save(() => saveAnswers(id, index, answers)),
        },
      );
      const expiry = setTimeout(() => close(room), MAX_AGE_MS);
      // Займаємо місце до запиту в базу, щоб два швидкі натискання не відкрили дві кімнати.
      rooms.set(id, { room, expiry });
      try {
        await db.query(
          "INSERT INTO sessions (id, user_id, quiz_id, name, code, questions) VALUES ($1, $2, $3, $4, $5, $6)",
          [id, userId, quiz.id, quiz.name, room.info.code, JSON.stringify(room.questions)],
        );
      } catch (error) {
        close(room);
        throw error;
      }
      sendToHost(room);
      return { id };
    },

    async join(
      code: string,
      name: string,
    ): Promise<JoinReply | { error: "session_not_found" | "session_full" | "name_taken" }> {
      const room = findByCode(code);
      if (!room || room.phase === "finished") return { error: "session_not_found" };
      if (room.isFull) return { error: "session_full" };
      if (room.hasName(name)) return { error: "name_taken" };

      const participantId = randomUUID();
      const participantKey = createSecret();
      // Займаємо ім'я до запиту в базу, інакше його встиг би взяти ще хтось.
      room.add(participantId, name);
      try {
        await db.query("INSERT INTO participants (id, session_id, name) VALUES ($1, $2, $3)", [
          participantId,
          room.info.id,
          name,
        ]);
      } catch (error) {
        room.remove(participantId);
        throw error;
      }
      // Поки йшов запит, ведучий міг закрити кімнату.
      if (!rooms.has(room.info.id)) return { error: "session_not_found" };
      members.set(hashSecret(participantKey), { room, participantId });
      return { participantKey };
    },

    // Перед зупинкою сервера.
    closeAll(): void {
      for (const room of list()) close(room);
    },

    // Чекає, доки результати потраплять у базу.
    flush: () => queue,
  };
}

export function registerSessions(app: FastifyInstance, db: pg.Pool, sessions: Sessions): void {
  app.post("/sessions", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const body = openSessionSchema.safeParse(request.body);
    if (!body.success) return fail(reply, 400, "invalid_data");
    const result = await sessions.open(user.id, body.data);
    if ("error" in result) return fail(reply, result.error === "quiz_not_found" ? 404 : 409, result.error);
    return reply.code(201).send(result);
  });

  // Облікового запису не треба. Межа заважає перебирати коди, але дозволяє
  // зайти цілій групі, яка для сервера має одну спільну адресу.
  app.post("/sessions/join", limitPerMinute(60), async (request, reply) => {
    const body = joinSchema.safeParse(request.body);
    if (!body.success) return fail(reply, 400, "invalid_data");
    const result = await sessions.join(body.data.code, body.data.name);
    if ("error" in result) return fail(reply, result.error === "session_not_found" ? 404 : 409, result.error);
    return reply.code(201).send(result);
  });
}
