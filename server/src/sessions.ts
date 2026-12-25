import { randomInt, randomUUID } from "node:crypto";
import {
  emptySchema,
  MAX_BOARD_EVENTS_PER_SECOND,
  noteSchema,
  strokePointsSchema,
  strokeStartSchema,
  type BoardChange,
} from "@kimnata/shared/board";
import {
  answerSchema,
  controlSchema,
  guessSchema,
  guestAuthSchema,
  joinSchema,
  openSessionSchema,
  pollStartSchema,
  removeWordSchema,
  sendWordSchema,
  voteSchema,
  type CloudWord,
  type JoinReply,
  type OpenSessionInput,
  type SessionReply,
} from "@kimnata/shared/sessions";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import type { Socket } from "socket.io";
import type { z } from "zod";
import { findUser } from "./auth.ts";
import { BoardRoom } from "./board-room.ts";
import { DrawingGameRoom, type SavedRound } from "./drawing-game-room.ts";
import { EventLimit, HOST_AUTHOR, type BoardOwner } from "./drawing-board.ts";
import { withTransaction } from "./db.ts";
import { fail, limitPerMinute } from "./http.ts";
import { prepareQuestions, QuizRoom, type SavedAnswer } from "./quiz-room.ts";
import { PollRoom, type SavedPoll } from "./poll-room.ts";
import { listQuizzes } from "./quizzes.ts";
import { controllersOf, type RelayServer } from "./relay.ts";
import type { Room, RoomInfo } from "./room.ts";
import { createSecret, hashSecret } from "./secrets.ts";
import { WheelRoom } from "./wheel-room.ts";
import { WordsRoom } from "./words-room.ts";

// Забуту кімнату сервер закриває сам.
const MAX_AGE_MS = 6 * 60 * 60 * 1000;

interface Member {
  room: Room;
  participantId: string;
}

// Усі пристрої власника: будь-який із них може бути великим екраном.
const screensOf = (userId: string) => `screens:${userId}`;
const participantRoom = (participantId: string) => `participant:${participantId}`;
// Усі учасники однієї кімнати: їм іде кожна зміна дошки.
const guestsOf = (sessionId: string) => `guests:${sessionId}`;

// Кімнати, у яких є дошка.
const hasBoard = (room: Room | undefined): room is Room & BoardOwner =>
  room instanceof BoardRoom || room instanceof DrawingGameRoom;

// Події дошки однакові для учасника й ведучого. Їх багато, тому спершу рахуємо,
// потім перевіряємо дані за схемою, а наприкінці — чи можна цьому автору малювати.
function handleBoard(socket: Socket, findOwner: () => BoardOwner | undefined, author: string): void {
  const limit = new EventLimit(MAX_BOARD_EVENTS_PER_SECOND);
  function on<T>(
    event: string,
    schema: z.ZodType<T>,
    isAllowed: (owner: BoardOwner) => boolean,
    run: (owner: BoardOwner, data: T) => SessionReply,
  ): void {
    socket.on(event, (data: unknown, ack: unknown) => {
      const owner = findOwner();
      const parsed = schema.safeParse(data);
      const reply: SessionReply = !limit.take()
        ? { ok: false, error: "too_many_events" }
        : !owner
          ? { ok: false, error: "wrong_activity" }
          : !parsed.success
            ? { ok: false, error: "invalid_data" }
            : !isAllowed(owner)
              ? { ok: false, error: "forbidden" }
              : run(owner, parsed.data);
      if (typeof ack === "function") ack(reply);
    });
  }
  const canDraw = (owner: BoardOwner) => owner.canDraw(author);
  on("board:stroke_start", strokeStartSchema, canDraw, ({ board }, stroke) =>
    board.startStroke(author, socket.id, stroke),
  );
  on("board:stroke_points", strokePointsSchema, canDraw, ({ board }, { points }) =>
    board.addPoints(socket.id, points),
  );
  // Закінчити лінію можна завжди: це лише звільняє з'єднання.
  on("board:stroke_end", emptySchema, () => true, ({ board }) => board.endStroke(socket.id));
  on(
    "board:note",
    noteSchema,
    (owner) => owner.allowsNotes && owner.canDraw(author),
    ({ board }, note) => board.addNote(author, note),
  );
  on("board:undo", emptySchema, canDraw, ({ board }) => board.undo(author));
  // Лінія, яку не закінчили, більше не чекає на точки.
  socket.on("disconnect", () => findOwner()?.board.endStroke(socket.id));
}

export type Sessions = ReturnType<typeof createSessions>;

// Кімнати, відкриті зараз. Поки гра триває, її стан є лише в пам'яті сервера.
export function createSessions(io: RelayServer, db: pg.Pool) {
  // Учасники мають окремий канал, у якому подій пристроїв просто немає.
  const guests = io.of("/guest");
  // Ключ: номер кімнати.
  const rooms = new Map<string, { room: Room; expiry: NodeJS.Timeout }>();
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

  function savePoll(sessionId: string, { index, text, options, counts }: SavedPoll): Promise<void> {
    return withTransaction(db, async (client) => {
      await client.query("UPDATE sessions SET asked_count = $1 WHERE id = $2", [index + 1, sessionId]);
      await client.query("INSERT INTO polls (session_id, poll_index, text, options, counts) VALUES ($1, $2, $3, $4, $5)", [
        sessionId,
        index,
        text,
        JSON.stringify(options),
        JSON.stringify(counts),
      ]);
    });
  }

  function saveRound(sessionId: string, { index, drawerId, word, guessedCount, scores }: SavedRound): Promise<void> {
    return withTransaction(db, async (client) => {
      await client.query("UPDATE sessions SET asked_count = $1 WHERE id = $2", [index + 1, sessionId]);
      await client.query(
        `INSERT INTO drawing_rounds (session_id, round_index, drawer_id, word, guessed_count)
         VALUES ($1, $2, $3, $4, $5)`,
        [sessionId, index, drawerId, word, guessedCount],
      );
      for (const { participantId, score } of scores) {
        await client.query("UPDATE participants SET score = $1 WHERE id = $2", [score, participantId]);
      }
    });
  }

  // Ведучий міг прибрати слово вже після завершення, тому список замінюємо повністю.
  function saveWords(sessionId: string, words: CloudWord[]): Promise<void> {
    return withTransaction(db, async (client) => {
      await client.query("UPDATE sessions SET asked_count = 1 WHERE id = $1", [sessionId]);
      await client.query("DELETE FROM cloud_words WHERE session_id = $1", [sessionId]);
      for (const { text, count } of words) {
        await client.query("INSERT INTO cloud_words (session_id, word, count) VALUES ($1, $2, $3)", [
          sessionId,
          text,
          count,
        ]);
      }
    });
  }

  function sendToHost(room: Room): void {
    const { userId } = room.info;
    io.to(controllersOf(userId)).emit("session:state", { session: room.hostState() });
    io.to(screensOf(userId)).emit("session:screen", { session: room.screenState() });
  }

  function sendToGuests(room: Room, onlyId?: string): void {
    for (const member of members.values()) {
      if (member.room !== room || (onlyId && member.participantId !== onlyId)) continue;
      // Кожен отримує власний стан: свої бали, місце й відповідь.
      guests.to(participantRoom(member.participantId)).emit("session:state", room.guestState(member.participantId));
    }
  }

  function sendBoardChange({ id, userId }: RoomInfo, change: BoardChange): void {
    guests.to(guestsOf(id)).emit("board:change", change);
    // to(...).to(...) надсилає один раз, навіть якщо з'єднання в обох групах.
    io.to(controllersOf(userId)).to(screensOf(userId)).emit("board:change", change);
  }

  function createCode(): string {
    for (;;) {
      const code = String(randomInt(1_000_000)).padStart(6, "0");
      if (!findByCode(code)) return code;
    }
  }

  function close(room: Room): void {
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
    void socket.join(guestsOf(room.info.id));
    // Хто зайшов пізніше або перезавантажив сторінку, отримує весь малюнок.
    if (hasBoard(room)) socket.emit("board:snapshot", { items: room.board.items() });
    // Надсилає повний стан і цій вкладці, тому перезавантаження нічого не губить.
    room.connected(participantId);
    socket.on("disconnect", () => room.disconnected(participantId));

    socket.on("quiz:answer", (data: unknown, ack: unknown) => {
      const answer = answerSchema.safeParse(data);
      const reply: SessionReply = !answer.success
        ? { ok: false, error: "invalid_data" }
        : room instanceof QuizRoom
          ? room.answer(participantId, answer.data.questionIndex, answer.data.option)
          : { ok: false, error: "wrong_activity" };
      if (typeof ack === "function") ack(reply);
    });

    socket.on("poll:vote", (data: unknown, ack: unknown) => {
      const vote = voteSchema.safeParse(data);
      const reply: SessionReply = !vote.success
        ? { ok: false, error: "invalid_data" }
        : room instanceof PollRoom
          ? room.vote(participantId, vote.data.pollIndex, vote.data.option)
          : { ok: false, error: "wrong_activity" };
      if (typeof ack === "function") ack(reply);
    });

    socket.on("drawing:guess", (data: unknown, ack: unknown) => {
      const guess = guessSchema.safeParse(data);
      const reply: SessionReply = !guess.success
        ? { ok: false, error: "invalid_data" }
        : room instanceof DrawingGameRoom
          ? room.guess(participantId, guess.data.roundIndex, guess.data.text)
          : { ok: false, error: "wrong_activity" };
      if (typeof ack === "function") ack(reply);
    });

    socket.on("words:send", (data: unknown, ack: unknown) => {
      const word = sendWordSchema.safeParse(data);
      const reply: SessionReply = !word.success
        ? { ok: false, error: "invalid_data" }
        : room instanceof WordsRoom
          ? room.send(participantId, word.data.text)
          : { ok: false, error: "wrong_activity" };
      if (typeof ack === "function") ack(reply);
    });

    handleBoard(socket, () => (hasBoard(room) && rooms.has(room.info.id) ? room : undefined), participantId);
  });

  io.on("connection", (socket) => {
    const { client } = socket.data;

    // Про чужу кімнату відповідаємо так само, як про неіснуючу.
    function findOwn(sessionId: string): Room | undefined {
      const room = rooms.get(sessionId)?.room;
      return room?.info.userId === client.userId ? room : undefined;
    }

    function control(data: unknown): SessionReply {
      if (client.role !== "controller") return { ok: false, error: "forbidden" };
      const event = controlSchema.safeParse(data);
      if (!event.success) return { ok: false, error: "invalid_data" };
      const room = findOwn(event.data.sessionId);
      if (!room) return { ok: false, error: "session_not_found" };
      if (event.data.command !== "close") return room.control(event.data.command);
      close(room);
      return { ok: true };
    }

    function startPoll(data: unknown): SessionReply {
      if (client.role !== "controller") return { ok: false, error: "forbidden" };
      const event = pollStartSchema.safeParse(data);
      if (!event.success) return { ok: false, error: "invalid_data" };
      const { sessionId, ...poll } = event.data;
      const room = findOwn(sessionId);
      if (!room) return { ok: false, error: "session_not_found" };
      return room instanceof PollRoom ? room.start(poll) : { ok: false, error: "wrong_activity" };
    }

    function removeWord(data: unknown): SessionReply {
      if (client.role !== "controller") return { ok: false, error: "forbidden" };
      const event = removeWordSchema.safeParse(data);
      if (!event.success) return { ok: false, error: "invalid_data" };
      const room = findOwn(event.data.sessionId);
      if (!room) return { ok: false, error: "session_not_found" };
      return room instanceof WordsRoom
        ? room.removeWord(event.data.text)
        : { ok: false, error: "wrong_activity" };
    }

    socket.on("words:remove", (data: unknown, ack: unknown) => {
      const reply = removeWord(data);
      if (typeof ack === "function") ack(reply);
    });
    socket.on("session:control", (data: unknown, ack: unknown) => {
      const reply = control(data);
      if (typeof ack === "function") ack(reply);
    });
    socket.on("poll:start", (data: unknown, ack: unknown) => {
      const reply = startPoll(data);
      if (typeof ack === "function") ack(reply);
    });

    // У власника лише одна відкрита кімната, тому номер кімнати дошці не потрібен.
    const findOwner = () => {
      const room = findByUser(client.userId);
      return hasBoard(room) ? room : undefined;
    };
    if (client.role === "controller") {
      handleBoard(socket, findOwner, HOST_AUTHOR);
      // Очистити спільну дошку може лише ведучий. У грі дошку очищає сервер перед раундом.
      socket.on("board:clear", (data: unknown, ack: unknown) => {
        const room = findByUser(client.userId);
        const reply: SessionReply = !emptySchema.safeParse(data).success
          ? { ok: false, error: "invalid_data" }
          : room instanceof BoardRoom
            ? room.board.clear()
            : { ok: false, error: "wrong_activity" };
        if (typeof ack === "function") ack(reply);
      });
    }

    const room = findByUser(client.userId);
    const owner = findOwner();
    if (client.role === "pc") {
      void socket.join(screensOf(client.userId));
      socket.emit("session:screen", { session: room?.screenState() ?? null });
      if (owner) socket.emit("board:snapshot", { items: owner.board.items() });
      return;
    }
    // null теж важливий: кімната могла закритися, поки зв'язку не було.
    socket.emit("session:state", { session: room?.hostState() ?? null });
    if (owner) socket.emit("board:snapshot", { items: owner.board.items() });
  });

  return {
    // Повертає номер кімнати або код помилки.
    async open(
      userId: string,
      input: OpenSessionInput,
    ): Promise<{ id: string } | { error: "quiz_not_found" | "session_active" }> {
      const quiz = input.activity === "quiz" ? (await listQuizzes(db, userId, input.quizId))[0] : null;
      if (quiz === undefined) return { error: "quiz_not_found" };
      const previous = findByUser(userId);
      if (previous && !previous.isFinished) return { error: "session_active" };
      if (previous) close(previous);

      const id = randomUUID();
      const info: RoomInfo = { id, code: createCode(), userId };
      const changed = (participantId?: string) => {
        // Закрита кімната ще втрачає з'єднання учасників, але показувати її не треба.
        const room = rooms.get(id)?.room;
        if (!room) return;
        sendToHost(room);
        sendToGuests(room, participantId);
      };
      const drew = (change: BoardChange) => sendBoardChange(info, change);
      function createRoom(): Room {
        switch (input.activity) {
          case "quiz":
            return new QuizRoom(
              {
                ...info,
                // Якщо вікторини немає, вище вже повернули quiz_not_found.
                quizName: quiz!.name,
                secondsPerQuestion: input.secondsPerQuestion,
                showNames: input.showNames,
              },
              prepareQuestions(quiz!.questions, input),
              { changed, revealed: (index, answers) => save(() => saveAnswers(id, index, answers)) },
            );
          case "poll":
            return new PollRoom(info, changed, (poll) => save(() => savePoll(id, poll)));
          case "board":
            return new BoardRoom(info, changed, drew);
          case "drawing":
            return new DrawingGameRoom(
              { ...info, laps: input.laps },
              { changed, drew, roundEnded: (round) => save(() => saveRound(id, round)) },
            );
          case "words":
            return new WordsRoom({ ...info, topic: input.topic }, changed, (words) =>
              save(() => saveWords(id, words)),
            );
          case "wheel":
            return new WheelRoom({ ...info, options: input.options }, changed);
        }
      }
      const room = createRoom();
      const expiry = setTimeout(() => close(room), MAX_AGE_MS);
      // Займаємо місце до запиту в базу, щоб два швидкі натискання не відкрили дві кімнати.
      rooms.set(id, { room, expiry });
      const questions = room instanceof QuizRoom ? room.questions : [];
      try {
        await db.query(
          `INSERT INTO sessions (id, user_id, activity, quiz_id, name, code, questions)
           VALUES ($1, $2, $3, $4, $5, $6, $7)`,
          [id, userId, input.activity, quiz?.id ?? null, room.title, info.code, JSON.stringify(questions)],
        );
      } catch (error) {
        close(room);
        throw error;
      }
      sendToHost(room);
      // Порожня дошка замінює малюнок попередньої кімнати на пульті й екрані.
      if (hasBoard(room)) {
        io.to(controllersOf(userId)).to(screensOf(userId)).emit("board:snapshot", { items: [] });
      }
      return { id };
    },

    async join(
      code: string,
      name: string,
    ): Promise<JoinReply | { error: "session_not_found" | "session_full" | "name_taken" }> {
      const room = findByCode(code);
      if (!room || room.isFinished) return { error: "session_not_found" };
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

    // Чи відкрита зараз ця кімната власника.
    isOpen: (userId: string, id: string) => rooms.get(id)?.room.info.userId === userId,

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
