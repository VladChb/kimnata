import type { QuizInput } from "@kimnata/shared/quizzes";
import {
  sessionParamsSchema,
  type DrawingResult,
  type PollResult,
  type SessionListItem,
  type SessionSummary,
  type WordsResult,
} from "@kimnata/shared/sessions";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { findUser } from "./auth.ts";
import { fail } from "./http.ts";
import type { Sessions } from "./sessions.ts";

interface SavedSession {
  id: string;
  name: string;
  createdAt: Date;
  // Лише ті питання, які справді поставили.
  questions: QuizInput["questions"];
  // Від найкращого. answers[i] — вибраний варіант у питанні i або null.
  participants: { name: string; score: number; answers: (number | null)[] }[];
}

async function listSessions(db: pg.Pool, userId: string): Promise<SessionListItem[]> {
  // Кімнати, де не завершили жодного питання чи голосування, у списку не потрібні.
  const result = await db.query<SessionListItem>(
    `SELECT s.id, s.activity, s.name, s.created_at AS "createdAt", count(p.id)::int AS "participantCount"
     FROM sessions s JOIN participants p ON p.session_id = s.id
     WHERE s.user_id = $1 AND s.asked_count > 0
     GROUP BY s.id
     ORDER BY s.created_at DESC
     LIMIT 100`,
    [userId],
  );
  return result.rows;
}

async function loadSession(db: pg.Pool, userId: string, id: string): Promise<SavedSession | undefined> {
  const sessions = await db.query<Omit<SavedSession, "participants"> & { askedCount: number }>(
    `SELECT id, name, created_at AS "createdAt", questions, asked_count AS "askedCount"
     FROM sessions WHERE id = $1 AND user_id = $2 AND activity = 'quiz'`,
    [id, userId],
  );
  const session = sessions.rows[0];
  if (!session) return undefined;
  const { askedCount, ...rest } = session;

  const participants = await db.query<{
    name: string;
    score: number;
    answers: { index: number; option: number }[];
  }>(
    `SELECT p.name, p.score,
       COALESCE(
         json_agg(json_build_object('index', a.question_index, 'option', a.option))
           FILTER (WHERE a.participant_id IS NOT NULL),
         '[]'
       ) AS answers
     FROM participants p LEFT JOIN answers a ON a.participant_id = p.id
     WHERE p.session_id = $1
     GROUP BY p.id
     ORDER BY p.score DESC, p.joined_at, p.id`,
    [id],
  );
  const questions = session.questions.slice(0, askedCount);
  return {
    ...rest,
    questions,
    participants: participants.rows.map(({ name, score, answers }) => ({
      name,
      score,
      answers: questions.map((_, index) => answers.find((answer) => answer.index === index)?.option ?? null),
    })),
  };
}

async function loadPolls(db: pg.Pool, userId: string, id: string): Promise<PollResult[]> {
  const result = await db.query<PollResult>(
    `SELECT p.text, p.options, p.counts
     FROM polls p JOIN sessions s ON s.id = p.session_id
     WHERE s.id = $1 AND s.user_id = $2
     ORDER BY p.poll_index`,
    [id, userId],
  );
  return result.rows;
}

async function loadDrawing(db: pg.Pool, userId: string, id: string): Promise<DrawingResult | undefined> {
  const owned = await db.query("SELECT 1 FROM sessions WHERE id = $1 AND user_id = $2 AND activity = 'drawing'", [
    id,
    userId,
  ]);
  if (owned.rowCount === 0) return undefined;
  const participants = await db.query<{ name: string; score: number }>(
    "SELECT name, score FROM participants WHERE session_id = $1 ORDER BY score DESC, joined_at, id",
    [id],
  );
  const rounds = await db.query<DrawingResult["rounds"][number]>(
    `SELECT p.name AS drawer, r.word, r.guessed_count AS "guessedCount"
     FROM drawing_rounds r JOIN participants p ON p.id = r.drawer_id
     WHERE r.session_id = $1
     ORDER BY r.round_index`,
    [id],
  );
  const scores = participants.rows.map(({ score }) => score);
  return {
    participants: participants.rows.map(({ name, score }) => ({ name, score, place: 1 + scores.indexOf(score) })),
    rounds: rounds.rows,
  };
}

async function loadWords(db: pg.Pool, userId: string, id: string): Promise<WordsResult | undefined> {
  const sessions = await db.query<{ name: string }>(
    "SELECT name FROM sessions WHERE id = $1 AND user_id = $2 AND activity = 'words'",
    [id, userId],
  );
  const session = sessions.rows[0];
  if (!session) return undefined;
  const words = await db.query<WordsResult["words"][number]>(
    `SELECT word AS text, count FROM cloud_words WHERE session_id = $1 ORDER BY count DESC, word`,
    [id],
  );
  return { name: session.name, words: words.rows };
}

// Однакові бали дають однакове місце.
const placeOf = (session: SavedSession, score: number) =>
  1 + session.participants.findIndex((other) => other.score === score);

function summarize(session: SavedSession): SessionSummary {
  const { id, name, createdAt, questions, participants } = session;
  return {
    id,
    name,
    createdAt,
    participants: participants.map(({ name, score }) => ({ name, score, place: placeOf(session, score) })),
    questions: questions.map(({ text, options, correctOption }, index) => ({
      text,
      correctAnswer: options[correctOption]!,
      correctCount: participants.filter(({ answers }) => answers[index] === correctOption).length,
    })),
  };
}

// Комірка CSV. Excel виконав би текст, що починається з «=», як формулу,
// а ім'я пише учасник, тому такий текст починаємо з апострофа.
export function csvCell(value: string | number): string {
  if (typeof value === "number") return String(value);
  const safe = /^[=+\-@\t\r]/.test(value) ? `'${value}` : value;
  return `"${safe.replaceAll('"', '""')}"`;
}

export function createCsv(session: SavedSession): string {
  const { questions, participants } = session;
  const rows = [
    ["Місце", "Ім'я", "Бали", "Правильних", ...questions.map(({ text }, index) => `${index + 1}. ${text}`)],
    ...participants.map(({ name, score, answers }) => [
      placeOf(session, score),
      name,
      score,
      answers.filter((option, index) => option === questions[index]!.correctOption).length,
      ...answers.map((option, index) => (option === null ? "" : questions[index]!.options[option]!)),
    ]),
    ["", "Правильна відповідь", "", "", ...questions.map((question) => question.options[question.correctOption]!)],
  ];
  // Український Excel ділить стовпці крапкою з комою, а за позначкою \uFEFF
  // на початку розпізнає UTF-8. Без неї замість кирилиці були б дивні знаки.
  return `\uFEFF${rows.map((row) => row.map(csvCell).join(";")).join("\r\n")}\r\n`;
}

// Результати минулих кімнат. Усі запити лише для власника кімнати.
export function registerSessionResults(app: FastifyInstance, db: pg.Pool, sessions: Sessions): void {
  app.get("/sessions", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    await sessions.flush();
    return { sessions: await listSessions(db, user.id) };
  });

  app.get("/sessions/:id/summary", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = sessionParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    // Відповіді на останнє питання ще можуть записуватися.
    await sessions.flush();
    const session = await loadSession(db, user.id, params.data.id);
    if (!session) return fail(reply, 404, "session_not_found");
    return summarize(session);
  });

  app.get("/sessions/:id/polls", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = sessionParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    await sessions.flush();
    const polls = await loadPolls(db, user.id, params.data.id);
    // У списку минулих ігор голосування є, лише якщо завершили хоч одне.
    if (polls.length === 0) return fail(reply, 404, "session_not_found");
    return { polls };
  });

  app.get("/sessions/:id/drawing", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = sessionParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    // Останній раунд ще може записуватися.
    await sessions.flush();
    const result = await loadDrawing(db, user.id, params.data.id);
    if (!result) return fail(reply, 404, "session_not_found");
    return result;
  });

  app.get("/sessions/:id/words", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = sessionParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    await sessions.flush();
    const result = await loadWords(db, user.id, params.data.id);
    return result ?? fail(reply, 404, "session_not_found");
  });

  // Видаляє гру назавжди. Імена, відповіді, голоси й слова зникають разом
  // із нею: у міграціях ці таблиці мають ON DELETE CASCADE.
  app.delete("/sessions/:id", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = sessionParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    // У відкриту кімнату ще записуються результати.
    if (sessions.isOpen(user.id, params.data.id)) return fail(reply, 409, "session_active");
    await sessions.flush();
    const result = await db.query("DELETE FROM sessions WHERE id = $1 AND user_id = $2", [params.data.id, user.id]);
    if (result.rowCount === 0) return fail(reply, 404, "session_not_found");
    return reply.code(204).send();
  });

  app.get("/sessions/:id/csv", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = sessionParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    await sessions.flush();
    const session = await loadSession(db, user.id, params.data.id);
    if (!session) return fail(reply, 404, "session_not_found");
    return reply.type("text/csv; charset=utf-8").send(createCsv(session));
  });
}
