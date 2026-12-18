import { z } from "zod";

export const deviceNameSchema = z.string().trim().min(1).max(50);

export const deviceParamsSchema = z.strictObject({ id: z.uuid() });

export const deviceRenameSchema = z.strictObject({ name: deviceNameSchema });
