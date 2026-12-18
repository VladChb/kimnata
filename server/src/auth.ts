import { createHash, randomBytes } from "node:crypto";
import rateLimit from "@fastify/rate-limit";
import { credentialsSchema, type AuthErrorCode } from "@kimnata/shared/auth";
import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import pg from "pg";
import { hashPassword, verifyPassword } from "./password.ts";

const TOKEN_DAYS = 30;

export interface User {
  id: string;
  email: string;
}

// Токен має 256 випадкових бітів, його не підібрати,
// тому тут вистачає швидкого SHA-256 замість Argon2id.
function hashToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

function readToken(request: FastifyRequest): string | undefined {
  return /^Bearer (\S+)$/.exec(request.headers.authorization ?? "")?.[1];
}

function fail(reply: FastifyReply, status: number, error: AuthErrorCode) {
  return reply.code(status).send({ error });
}

async function createToken(db: pg.Pool, userId: string): Promise<string> {
  const token = randomBytes(32).toString("base64url");
  await db.query("DELETE FROM auth_tokens WHERE user_id = $1 AND expires_at <= now()", [userId]);
  await db.query(
    `INSERT INTO auth_tokens (token_hash, user_id, expires_at)
     VALUES ($1, $2, now() + make_interval(days => $3))`,
    [hashToken(token), userId, TOKEN_DAYS],
  );
  return token;
}

// Повертає власника токена або undefined, якщо токен невідомий чи прострочений.
export async function findUser(db: pg.Pool, request: FastifyRequest): Promise<User | undefined> {
  const token = readToken(request);
  if (!token) return undefined;
  const result = await db.query<User>(
    `SELECT users.id, users.email
     FROM auth_tokens JOIN users ON users.id = auth_tokens.user_id
     WHERE auth_tokens.token_hash = $1 AND auth_tokens.expires_at > now()`,
    [hashToken(token)],
  );
  return result.rows[0];
}

export async function registerAuth(app: FastifyInstance, db: pg.Pool, attemptsPerMinute: number) {
  await app.register(rateLimit, { global: false });
  // Обмеження діє окремо для кожного запиту й кожної IP-адреси.
  const limited = { config: { rateLimit: { max: attemptsPerMinute, timeWindow: "1 minute" } } };

  // Хеш для невідомої пошти: відповідь триває стільки ж, як і для відомої,
  // тому за часом не дізнатися, чи зареєстрована пошта.
  const unknownUserHash = await hashPassword(randomBytes(16).toString("hex"));

  app.setErrorHandler((error, _request, reply) => {
    const status = (error as { statusCode?: number }).statusCode ?? 500;
    if (status === 429) return fail(reply, 429, "too_many_attempts");
    if (status < 500) return fail(reply, status, "invalid_data");
    console.error("Помилка запиту:", error);
    return fail(reply, 500, "internal_error");
  });

  app.post("/auth/register", limited, async (request, reply) => {
    const data = credentialsSchema.safeParse(request.body);
    if (!data.success) return fail(reply, 400, "invalid_data");

    const { email, password } = data.data;
    const passwordHash = await hashPassword(password);
    try {
      const result = await db.query<User>(
        "INSERT INTO users (email, password_hash) VALUES ($1, $2) RETURNING id, email",
        [email, passwordHash],
      );
      const user = result.rows[0]!;
      return reply.code(201).send({ token: await createToken(db, user.id), user });
    } catch (error) {
      if (error instanceof pg.DatabaseError && error.constraint === "users_email_key") {
        return fail(reply, 409, "email_taken");
      }
      throw error;
    }
  });

  app.post("/auth/login", limited, async (request, reply) => {
    const data = credentialsSchema.safeParse(request.body);
    if (!data.success) return fail(reply, 400, "invalid_data");

    const { email, password } = data.data;
    const result = await db.query<User & { password_hash: string }>(
      "SELECT id, email, password_hash FROM users WHERE lower(email) = $1",
      [email],
    );
    const user = result.rows[0];
    const isCorrect = await verifyPassword(password, user?.password_hash ?? unknownUserHash);
    if (!user || !isCorrect) return fail(reply, 401, "invalid_credentials");

    return { token: await createToken(db, user.id), user: { id: user.id, email: user.email } };
  });

  app.get("/auth/me", async (request, reply) => {
    const user = await findUser(db, request);
    return user ? { user } : fail(reply, 401, "unauthorized");
  });

  app.post("/auth/logout", async (request, reply) => {
    const token = readToken(request);
    if (!token) return fail(reply, 401, "unauthorized");
    await db.query("DELETE FROM auth_tokens WHERE token_hash = $1", [hashToken(token)]);
    return reply.code(204).send();
  });
}
