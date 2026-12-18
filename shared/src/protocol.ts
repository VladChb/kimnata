import { z } from "zod";

// Схема zod описує дозволені дані. Тип TypeScript виводимо з неї,
// щоб не описувати те саме двічі.

export const actionSchema = z.discriminatedUnion("type", [
  z.strictObject({
    type: z.literal("open_url"),
    url: z.url({ protocol: /^https?$/ }).max(2048),
  }),
  z.strictObject({
    type: z.literal("slides"),
    command: z.enum(["next", "previous", "black"]),
  }),
  z.strictObject({
    type: z.literal("media"),
    command: z.enum(["play_pause", "next", "previous"]),
  }),
]);

// Пульт показує токен власника, ПК показує ключ пристрою.
export const connectSchema = z.union([
  z.strictObject({ token: z.string().min(1).max(100) }),
  z.strictObject({ deviceKey: z.string().min(1).max(100) }),
]);

export const executeSchema = z.strictObject({
  commandId: z.uuid(),
  deviceId: z.uuid(),
  action: actionSchema,
});

export const resultSchema = z.strictObject({
  commandId: z.uuid(),
  ok: z.boolean(),
  error: z.string().max(200).optional(),
});

export type Action = z.infer<typeof actionSchema>;
export type CommandResult = z.infer<typeof resultSchema>;

// Причина, з якої сервер відхилив з'єднання.
export type ConnectError = "unauthorized" | "internal_error";

export type ErrorCode =
  | "invalid_data"
  | "forbidden"
  | "device_offline"
  | "duplicate_command"
  | "unknown_command";

export type Reply =
  | { ok: true }
  | { ok: false; error: ErrorCode };
