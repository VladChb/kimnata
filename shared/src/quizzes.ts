import { z } from "zod";

export const questionSchema = z
  .strictObject({
    text: z.string().trim().min(1).max(300),
    options: z.array(z.string().trim().min(1).max(100)).min(2).max(6),
    // Номер правильного варіанта, перший має номер 0.
    correctOption: z.int().min(0),
    // Показуємо після завершення питання. Може бути порожнім.
    explanation: z.string().trim().max(500),
  })
  .refine(({ options, correctOption }) => correctOption < options.length)
  // Два однакові варіанти, з яких правильний лише один, збили б учасників.
  .refine(({ options }) => new Set(options.map((option) => option.toLowerCase())).size === options.length);

// Порядок питань — це порядок у масиві.
export const quizSchema = z.strictObject({
  name: z.string().trim().min(1).max(50),
  category: z.enum(["geography", "history", "science", "technology", "culture", "other"]),
  questions: z.array(questionSchema).min(1).max(50),
});

export const quizParamsSchema = z.strictObject({ id: z.uuid() });

export type QuizInput = z.infer<typeof quizSchema>;

// Містить правильні відповіді, тому лише для власника, не для учасників.
export type Quiz = QuizInput & { id: string };
