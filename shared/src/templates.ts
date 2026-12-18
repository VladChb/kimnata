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
