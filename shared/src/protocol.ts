import { z } from "zod";

// Схема zod описує дозволені дані. Тип TypeScript виводимо з неї,
// щоб не описувати те саме двічі.

const levelSchema = z.int().min(0).max(100);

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
  z.strictObject({
    type: z.literal("set_volume"),
    level: levelSchema,
  }),
  z.strictObject({
    type: z.literal("mute"),
    muted: z.boolean(),
  }),
  z.strictObject({
    type: z.literal("power"),
    command: z.enum(["lock", "sleep", "shutdown"]),
  }),
  z.strictObject({
    type: z.literal("open_app"),
    appId: z.uuid(),
  }),
  z.strictObject({
    type: z.literal("open_file"),
    fileId: z.uuid(),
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

// Поточна гучність, яку повідомляє ПК.
export const soundSchema = z.strictObject({
  level: levelSchema,
  muted: z.boolean(),
});

// Програми й файли, які власник додав на самому ПК.
// Шляху тут немає: strictObject відхилить навіть випадково надісланий.
export const itemsSchema = z.strictObject({
  items: z
    .array(
      z.strictObject({
        id: z.uuid(),
        kind: z.enum(["app", "file"]),
        name: z.string().min(1).max(50),
      }),
    )
    .max(30),
});

export type Action = z.infer<typeof actionSchema>;
export type CommandResult = z.infer<typeof resultSchema>;
export type Sound = z.infer<typeof soundSchema>;
export type LaunchItem = z.infer<typeof itemsSchema>["items"][number];

// Причина, з якої сервер відхилив з'єднання.
export type ConnectError = "unauthorized" | "internal_error";

export type ErrorCode =
  | "invalid_data"
  | "forbidden"
  | "device_offline"
  | "duplicate_command"
  | "unknown_command"
  | "template_not_found"
  | "template_empty"
  | "template_running"
  | "template_not_running"
  | "internal_error";

export type Reply =
  | { ok: true }
  | { ok: false; error: ErrorCode };
