import { deviceParamsSchema, deviceRenameSchema } from "@kimnata/shared/devices";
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

export interface DeviceInfo {
  id: string;
  name: string;
  platform: Platform;
  lastSeenAt: Date | null;
}

export async function listDevices(db: pg.Pool, userId: string): Promise<DeviceInfo[]> {
  const result = await db.query<DeviceInfo>(
    `SELECT id, name, platform, last_seen_at AS "lastSeenAt"
     FROM devices WHERE user_id = $1 ORDER BY created_at`,
    [userId],
  );
  return result.rows;
}

export async function markDeviceSeen(db: pg.Pool, deviceId: string): Promise<void> {
  await db.query("UPDATE devices SET last_seen_at = now() WHERE id = $1", [deviceId]);
}

// Що зробити з відкритими з'єднаннями після зміни пристрою.
interface DeviceEvents {
  deviceRenamed(userId: string, deviceId: string, name: string): void;
  deviceRemoved(userId: string, deviceId: string): void;
}

export function registerDevices(app: FastifyInstance, db: pg.Pool, events: DeviceEvents): void {
  app.get("/devices", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    return { devices: await listDevices(db, user.id) };
  });

  // Умова user_id у запиті не дає змінити чужий пристрій.
  // Для нього відповідь така сама, як для неіснуючого.
  app.patch("/devices/:id", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = deviceParamsSchema.safeParse(request.params);
    const body = deviceRenameSchema.safeParse(request.body);
    if (!params.success || !body.success) return fail(reply, 400, "invalid_data");

    const { id } = params.data;
    const { name } = body.data;
    const result = await db.query("UPDATE devices SET name = $1 WHERE id = $2 AND user_id = $3", [
      name,
      id,
      user.id,
    ]);
    if (result.rowCount === 0) return fail(reply, 404, "device_not_found");
    events.deviceRenamed(user.id, id, name);
    return { id, name };
  });

  // Разом із рядком зникає хеш ключа, тому ключ більше не діє.
  app.delete("/devices/:id", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = deviceParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");

    const { id } = params.data;
    const result = await db.query("DELETE FROM devices WHERE id = $1 AND user_id = $2", [id, user.id]);
    if (result.rowCount === 0) return fail(reply, 404, "device_not_found");
    events.deviceRemoved(user.id, id);
    return reply.code(204).send();
  });
}
