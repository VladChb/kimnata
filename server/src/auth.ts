import { randomBytes } from "node:crypto";
import { credentialsSchema } from "@kimnata/shared/auth";
import type { FastifyInstance, FastifyRequest } from "fastify";
import pg from "pg";
import { fail, limitPerMinute } from "./http.ts";
import { hashPassword, verifyPassword } from "./password.ts";
import { createSecret, hashSecret } from "./secrets.ts";

const TOKEN_DAYS = 30;

export interface User {
  id: string;
  email: string;
}

function readToken(request: FastifyRequest): string | undefined {
  return /^Bearer (\S+)$/.exec(request.headers.authorization ?? "")?.[1];
}

async function createToken(db: pg.Pool, userId: string): Promise<string> {
  const token = createSecret();
  await db.query("DELETE FROM auth_tokens WHERE user_id = $1 AND expires_at <= now()", [userId]);
  await db.query(
    `INSERT INTO auth_tokens (token_hash, user_id, expires_at)
     VALUES ($1, $2, now() + make_interval(days => $3))`,
    [hashSecret(token), userId, TOKEN_DAYS],
  );
  return token;
}

// Повертає власника токена або undefined, якщо токен невідомий чи прострочений.
export async function findUserByToken(db: pg.Pool, token: string): Promise<User | undefined> {
  const result = await db.query<User>(
    `SELECT users.id, users.email
     FROM auth_tokens JOIN users ON users.id = auth_tokens.user_id
     WHERE auth_tokens.token_hash = $1 AND auth_tokens.expires_at > now()`,
    [hashSecret(token)],
  );
  return result.rows[0];
}

export async function findUser(db: pg.Pool, request: FastifyRequest): Promise<User | undefined> {
  const token = readToken(request);
  return token ? findUserByToken(db, token) : undefined;
}

export async function registerAuth(
  app: FastifyInstance,
  db: pg.Pool,
  attemptsPerMinute: number,
  onLogout: (tokenHash: string) => void,
) {
  const limited = limitPerMinute(attemptsPerMinute);

  // Хеш для невідомої пошти: відповідь триває стільки ж, як і для відомої,
  // тому за часом не дізнатися, чи зареєстрована пошта.
  const unknownUserHash = await hashPassword(randomBytes(16).toString("hex"));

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
    const tokenHash = hashSecret(token);
    await db.query("DELETE FROM auth_tokens WHERE token_hash = $1", [tokenHash]);
    onLogout(tokenHash);
    return reply.code(204).send();
  });
}
