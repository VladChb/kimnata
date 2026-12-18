import type { QuizInput } from "@kimnata/shared/quizzes";
import { sessionParamsSchema, type SessionListItem, type SessionSummary } from "@kimnata/shared/sessions";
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
  // Кімнати, де не зіграли жодного питання, у списку не потрібні.
  const result = await db.query<SessionListItem>(
    `SELECT s.id, s.name, s.created_at AS "createdAt", count(p.id)::int AS "participantCount"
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
     FROM sessions WHERE id = $1 AND user_id = $2`,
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

// Результати зіграних вікторин. Усі запити лише для власника кімнати.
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
