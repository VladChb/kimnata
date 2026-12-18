import { z } from "zod";

export const credentialsSchema = z.strictObject({
  // Прибираємо пробіли й великі літери, потім перевіряємо формат.
  email: z.string().trim().toLowerCase().pipe(z.email().max(254)),
  password: z.string().min(8).max(128),
});

export type AuthErrorCode =
  | "invalid_data"
  | "email_taken"
  | "invalid_credentials"
  | "unauthorized"
  | "too_many_attempts"
  | "internal_error";
