import { quizParamsSchema, quizSchema, type Quiz, type QuizInput } from "@kimnata/shared/quizzes";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { findUser } from "./auth.ts";
import { withTransaction } from "./db.ts";
import { fail } from "./http.ts";

// 50 найдовших питань кирилицею займають близько 150 КБ.
const bodyLimit = 300_000;

// Повертає вікторини власника або одну з них, якщо вказано quizId.
export async function listQuizzes(
  db: pg.Pool | pg.PoolClient,
  userId: string,
  quizId?: string,
): Promise<Quiz[]> {
  // Питання є в кожної вікторини, тому звичайного JOIN досить.
  const result = await db.query<Quiz>(
    `SELECT z.id, z.name, z.category,
       json_agg(
         json_build_object(
           'text', q.text,
           'options', q.options,
           'correctOption', q.correct_option,
           'explanation', q.explanation
         ) ORDER BY q.position
       ) AS questions
     FROM quizzes z
     JOIN questions q ON q.quiz_id = z.id
     WHERE z.user_id = $1 AND ($2::uuid IS NULL OR z.id = $2)
     GROUP BY z.id
     ORDER BY z.created_at, z.id`,
    [userId, quizId ?? null],
  );
  return result.rows;
}

async function insertQuestions(db: pg.PoolClient, quizId: string, input: QuizInput): Promise<void> {
  for (const [position, { text, options, correctOption, explanation }] of input.questions.entries()) {
    await db.query(
      `INSERT INTO questions (quiz_id, position, text, options, correct_option, explanation)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      // Без JSON.stringify драйвер pg записав би масив як масив PostgreSQL, а не JSON.
      [quizId, position, text, JSON.stringify(options), correctOption, explanation],
    );
  }
}

export function registerQuizzes(app: FastifyInstance, db: pg.Pool): void {
  app.get("/quizzes", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    return { quizzes: await listQuizzes(db, user.id) };
  });

  app.post("/quizzes", { bodyLimit }, async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const body = quizSchema.safeParse(request.body);
    if (!body.success) return fail(reply, 400, "invalid_data");

    const quiz = await withTransaction(db, async (client) => {
      const result = await client.query<{ id: string }>(
        "INSERT INTO quizzes (user_id, name, category) VALUES ($1, $2, $3) RETURNING id",
        [user.id, body.data.name, body.data.category],
      );
      const id = result.rows[0]!.id;
      await insertQuestions(client, id, body.data);
      return (await listQuizzes(client, user.id, id))[0]!;
    });
    return reply.code(201).send(quiz);
  });

  // Замінює вікторину повністю. Транзакція не дає зберегти її наполовину.
  app.put("/quizzes/:id", { bodyLimit }, async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = quizParamsSchema.safeParse(request.params);
    const body = quizSchema.safeParse(request.body);
    if (!params.success || !body.success) return fail(reply, 400, "invalid_data");

    const { id } = params.data;
    const quiz = await withTransaction(db, async (client) => {
      const updated = await client.query(
        "UPDATE quizzes SET name = $1, category = $2 WHERE id = $3 AND user_id = $4",
        [body.data.name, body.data.category, id, user.id],
      );
      if (updated.rowCount === 0) return undefined;
      await client.query("DELETE FROM questions WHERE quiz_id = $1", [id]);
      await insertQuestions(client, id, body.data);
      return (await listQuizzes(client, user.id, id))[0];
    });
    return quiz ?? fail(reply, 404, "quiz_not_found");
  });

  app.delete("/quizzes/:id", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = quizParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");

    const result = await db.query("DELETE FROM quizzes WHERE id = $1 AND user_id = $2", [params.data.id, user.id]);
    if (result.rowCount === 0) return fail(reply, 404, "quiz_not_found");
    return reply.code(204).send();
  });

  app.post("/quizzes/:id/copy", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = quizParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");

    const quiz = await withTransaction(db, async (client) => {
      // 42 символи назви разом із « (копія)» дають найбільшу довжину 50.
      const result = await client.query<{ id: string }>(
        `INSERT INTO quizzes (user_id, name, category)
         SELECT user_id, left(name, 42) || ' (копія)', category
         FROM quizzes WHERE id = $1 AND user_id = $2 RETURNING id`,
        [params.data.id, user.id],
      );
      const copy = result.rows[0];
      if (!copy) return undefined;
      await client.query(
        `INSERT INTO questions (quiz_id, position, text, options, correct_option, explanation)
         SELECT $1, position, text, options, correct_option, explanation
         FROM questions WHERE quiz_id = $2`,
        [copy.id, params.data.id],
      );
      return (await listQuizzes(client, user.id, copy.id))[0];
    });
    if (!quiz) return fail(reply, 404, "quiz_not_found");
    return reply.code(201).send(quiz);
  });
}
