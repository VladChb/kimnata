import { connectSchema } from "@kimnata/shared";
import type pg from "pg";
import { findUserByToken } from "./auth.ts";
import { findDevice } from "./devices.ts";
import { hashSecret } from "./secrets.ts";

// Хто підключився. Це вирішує сервер за базою, а не сам клієнт.
export type Client =
  | { role: "controller"; userId: string; tokenHash: string }
  | { role: "pc"; userId: string; deviceId: string; name: string };

// Повертає undefined, якщо токен або ключ не діє.
export type Authenticate = (auth: unknown) => Promise<Client | undefined>;

export function createAuthenticate(db: pg.Pool): Authenticate {
  return async (auth) => {
    const data = connectSchema.safeParse(auth);
    if (!data.success) return undefined;

    if ("token" in data.data) {
      const { token } = data.data;
      const user = await findUserByToken(db, token);
      return user && { role: "controller", userId: user.id, tokenHash: hashSecret(token) };
    }
    const device = await findDevice(db, data.data.deviceKey);
    return device && { role: "pc", userId: device.userId, deviceId: device.id, name: device.name };
  };
}
