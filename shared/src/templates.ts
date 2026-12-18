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
  actions: z.array(templateActionSchema).min(1).max(50),
});

export const templateParamsSchema = z.strictObject({ id: z.uuid() });

export type TemplateInput = z.infer<typeof templateSchema>;
export type Template = TemplateInput & { id: string };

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
  startedAt: Date;
  finishedAt: Date | null;
  steps: RunStep[];
}
