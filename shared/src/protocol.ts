import { z } from "zod";
import { citySchema } from "./weather.ts";

// Схема zod описує дозволені дані. Тип TypeScript виводимо з неї,
// щоб не описувати те саме двічі.

const levelSchema = z.int().min(0).max(100);

const colorSchema = z.string().regex(/^#[0-9A-F]{6}$/);
const sizeSchema = z.enum(["small", "medium", "large"]);

// Що показати на весь екран. Фото береться зі списку на самому пристрої.
export const widgetSchema = z.discriminatedUnion("kind", [
  z.strictObject({
    kind: z.literal("clock"),
    color: colorSchema,
    background: colorSchema,
    size: sizeSchema,
  }),
  z.strictObject({
    kind: z.literal("timer"),
    // Від секунди до доби.
    seconds: z.int().min(1).max(86_400),
    color: colorSchema,
    background: colorSchema,
    size: sizeSchema,
  }),
  z.strictObject({
    kind: z.literal("photo"),
    fileId: z.uuid(),
    background: colorSchema,
    size: sizeSchema,
  }),
  z.strictObject({
    kind: z.literal("calendar"),
    color: colorSchema,
    background: colorSchema,
    size: sizeSchema,
  }),
  z.strictObject({
    kind: z.literal("weather"),
    // Погоду пристрій питає в сервера, тут лише місто.
    city: citySchema,
    color: colorSchema,
    background: colorSchema,
    size: sizeSchema,
  }),
  // Сховати віджет.
  z.strictObject({ kind: z.literal("none") }),
]);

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
  z.strictObject({
    type: z.literal("show_widget"),
    widget: widgetSchema,
  }),
  // Великий екран кімнати. Власник має лише одну відкриту кімнату,
  // тому її номер не потрібен, і дію можна наперед додати до шаблону.
  z.strictObject({ type: z.literal("show_session") }),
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
        // Зображення можна показати віджетом «Фото».
        isPhoto: z.boolean().optional(),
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
