import { z } from "zod";
import type { QuizInput } from "./quizzes.ts";

// Запит до ШІ-помічника: запропонувати питання для вікторини.
export const suggestSchema = z.strictObject({
  topic: z.string().trim().min(1).max(200),
  count: z.int().min(1).max(10),
});

export type SuggestInput = z.infer<typeof suggestSchema>;

// Питання ще не збережено: спершу їх перевіряє людина.
export interface Suggestions {
  questions: QuizInput["questions"];
}
