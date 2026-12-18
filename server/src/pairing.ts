import { randomInt } from "node:crypto";
import {
  CODE_ALPHABET,
  CODE_LENGTH,
  pairingClaimSchema,
  pairingCodeSchema,
  pairingStartSchema,
} from "@kimnata/shared/pairing";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { findUser } from "./auth.ts";
import { fail, limitPerMinute } from "./http.ts";
import { createSecret, hashSecret } from "./secrets.ts";

const CODE_MINUTES = 5;
// Пристрій питає про підтвердження кожні кілька секунд.
const CLAIMS_PER_MINUTE = 60;

function createCode(): string {
  let code = "";
  for (let i = 0; i < CODE_LENGTH; i++) code += CODE_ALPHABET[randomInt(CODE_ALPHABET.length)];
  return code;
}

export function registerPairing(app: FastifyInstance, db: pg.Pool, attemptsPerMinute: number): void {
  const limited = limitPerMinute(attemptsPerMinute);

  app.post("/pairing/start", limited, async (request, reply) => {
    const data = pairingStartSchema.safeParse(request.body);
    if (!data.success) return fail(reply, 400, "invalid_data");

    const code = createCode();
    const secret = createSecret();
    await db.query("DELETE FROM pairing_requests WHERE expires_at <= now()");
    const result = await db.query<{ expiresAt: Date }>(
      `INSERT INTO pairing_requests (code_hash, secret_hash, name, platform, expires_at)
       VALUES ($1, $2, $3, $4, now() + make_interval(mins => $5))
       RETURNING expires_at AS "expiresAt"`,
      [hashSecret(code), hashSecret(secret), data.data.name, data.data.platform, CODE_MINUTES],
    );
    return reply.code(201).send({ code, secret, expiresAt: result.rows[0]!.expiresAt });
  });

  app.post("/pairing/lookup", limited, async (request, reply) => {
    if (!(await findUser(db, request))) return fail(reply, 401, "unauthorized");
    const data = pairingCodeSchema.safeParse(request.body);
    if (!data.success) return fail(reply, 400, "invalid_data");

    const result = await db.query(
      `SELECT name, platform FROM pairing_requests
       WHERE code_hash = $1 AND approved_by IS NULL AND expires_at > now()`,
      [hashSecret(data.data.code)],
    );
    return result.rows[0] ?? fail(reply, 404, "pairing_not_found");
  });

  app.post("/pairing/confirm", limited, async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const data = pairingCodeSchema.safeParse(request.body);
    if (!data.success) return fail(reply, 400, "invalid_data");

    // Умова approved_by IS NULL не дає підтвердити один код двічі.
    const result = await db.query(
      `UPDATE pairing_requests SET approved_by = $1
       WHERE code_hash = $2 AND approved_by IS NULL AND expires_at > now()
       RETURNING name, platform`,
      [user.id, hashSecret(data.data.code)],
    );
    return result.rows[0] ?? fail(reply, 404, "pairing_not_found");
  });

  app.post("/pairing/claim", limitPerMinute(CLAIMS_PER_MINUTE), async (request, reply) => {
    const data = pairingClaimSchema.safeParse(request.body);
    if (!data.success) return fail(reply, 400, "invalid_data");
    const secretHash = hashSecret(data.data.secret);

    // Один запит видаляє підтверджений рядок і створює пристрій,
    // тому два одночасні звернення не отримають два ключі.
    const deviceKey = createSecret();
    const created = await db.query<{ id: string }>(
      `WITH approved AS (
         DELETE FROM pairing_requests
         WHERE secret_hash = $1 AND approved_by IS NOT NULL AND expires_at > now()
         RETURNING approved_by, name, platform
       )
       INSERT INTO devices (user_id, name, platform, key_hash)
       SELECT approved_by, name, platform, $2 FROM approved
       RETURNING id`,
      [secretHash, hashSecret(deviceKey)],
    );
    const device = created.rows[0];
    if (device) return { status: "approved", deviceId: device.id, deviceKey };

    const waiting = await db.query(
      "SELECT 1 FROM pairing_requests WHERE secret_hash = $1 AND expires_at > now()",
      [secretHash],
    );
    if (waiting.rowCount === 0) return fail(reply, 404, "pairing_not_found");
    return reply.code(202).send({ status: "pending" });
  });
}
