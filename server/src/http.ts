import type { ApiErrorCode } from "@kimnata/shared/errors";
import type { FastifyInstance, FastifyReply } from "fastify";

export function fail(reply: FastifyReply, status: number, error: ApiErrorCode) {
  return reply.code(status).send({ error });
}

// Обмеження діє окремо для кожного запиту й кожної IP-адреси.
export function limitPerMinute(max: number) {
  return { config: { rateLimit: { max, timeWindow: "1 minute" } } };
}

export function handleErrors(app: FastifyInstance): void {
  app.setErrorHandler((error, _request, reply) => {
    const status = (error as { statusCode?: number }).statusCode ?? 500;
    if (status === 429) return fail(reply, 429, "too_many_attempts");
    if (status < 500) return fail(reply, status, "invalid_data");
    console.error("Помилка запиту:", error);
    return fail(reply, 500, "internal_error");
  });
}
