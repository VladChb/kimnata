import { z } from "zod";
import { actionSchema } from "./protocol.ts";

const templateActionSchema = z.strictObject({
  deviceId: z.uuid(),
  // Пауза перед дією, до години.
  delaySeconds: z.int().min(0).max(3600),
  // Та сама схема, що й для команд пульта, тому заборонену дію
  // не можна сховати в шаблоні.
  action: actionSchema,
});

// Порядок дій — це порядок у масиві.
export const templateSchema = z.strictObject({
  name: z.string().trim().min(1).max(50),
  offlinePolicy: z.enum(["skip", "wait", "cancel"]),
  // Вигляд намальованої кімнати на головному екрані.
  scene: z.enum(["day", "defence", "cinema", "study", "night"]).default("day"),
  actions: z.array(templateActionSchema).min(1).max(50),
});

export const templateParamsSchema = z.strictObject({ id: z.uuid() });

export type TemplateInput = z.infer<typeof templateSchema>;

export const scheduleSchema = z.strictObject({
  // Дні тижня: 1 — понеділок, 7 — неділя.
  days: z
    .array(z.int().min(1).max(7))
    .min(1)
    .refine((days) => new Set(days).size === days.length),
  time: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/),
  enabled: z.boolean(),
});

export type TemplateSchedule = z.infer<typeof scheduleSchema>;
export type Template = TemplateInput & { id: string; schedule: TemplateSchedule | null };

// Дані подій template:run і template:stop.
export const templateEventSchema = z.strictObject({ templateId: z.uuid() });

export type StepState =
  | "pending" // ще не дійшла черга
  | "delay" // триває пауза перед дією
  | "waiting" // чекає, доки ПК з'явиться в мережі
  | "running" // команду надіслано на ПК
  | "done"
  | "failed"
  | "skipped";

export type RunState =
  | "running"
  | "finished" // дійшли до кінця, хоча окремі дії могли не вдатися
  | "stopped" // зупинив власник
  | "cancelled" // пристрій офлайн, а правило шаблону «скасувати»
  | "interrupted"; // зупинився сервер

// Назву пристрою копіюємо, бо пізніше його можуть видалити.
export type RunStep = TemplateInput["actions"][number] & {
  deviceName: string;
  state: StepState;
  error?: string;
};

export interface TemplateRun {
  id: string;
  templateId: string;
  state: RunState;
  // true, якщо запустив розклад, а не людина.
  scheduled: boolean;
  startedAt: Date;
  finishedAt: Date | null;
  steps: RunStep[];
}
