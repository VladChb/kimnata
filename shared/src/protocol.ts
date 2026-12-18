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
    direction: z.enum(["next", "previous"]),
  }),
]);

export const helloSchema = z.strictObject({
  role: z.enum(["controller", "pc"]),
  name: z.string().trim().min(1).max(50),
});

export const executeSchema = z.strictObject({
  commandId: z.uuid(),
  deviceId: z.string().min(1).max(100),
  action: actionSchema,
});

export const resultSchema = z.strictObject({
  commandId: z.uuid(),
  ok: z.boolean(),
  error: z.string().max(200).optional(),
});

export type Action = z.infer<typeof actionSchema>;
export type Role = z.infer<typeof helloSchema>["role"];
export type CommandResult = z.infer<typeof resultSchema>;

export type ErrorCode =
  | "invalid_data"
  | "already_registered"
  | "forbidden"
  | "device_offline"
  | "duplicate_command"
  | "unknown_command";

export type Reply =
  | { ok: true; deviceId?: string }
  | { ok: false; error: ErrorCode };
