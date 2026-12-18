import type { Platform } from "@kimnata/shared/pairing";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { findUser } from "./auth.ts";
import { fail } from "./http.ts";
import { hashSecret } from "./secrets.ts";

export interface Device {
  id: string;
  userId: string;
  name: string;
  platform: Platform;
}

// Повертає пристрій за його ключем або undefined, якщо ключ не діє.
export async function findDevice(db: pg.Pool, deviceKey: string): Promise<Device | undefined> {
  const result = await db.query<Device>(
    `SELECT id, user_id AS "userId", name, platform FROM devices WHERE key_hash = $1`,
    [hashSecret(deviceKey)],
  );
  return result.rows[0];
}

export function registerDevices(app: FastifyInstance, db: pg.Pool): void {
  app.get("/devices", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");

    const result = await db.query(
      `SELECT id, name, platform, last_seen_at AS "lastSeenAt"
       FROM devices WHERE user_id = $1 ORDER BY created_at`,
      [user.id],
    );
    return { devices: result.rows };
  });
}
