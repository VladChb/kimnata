import { z } from "zod";

// Налаштування кімнати, яку відкриває ведучий.
export const openSessionSchema = z.strictObject({
  quizId: z.uuid(),
  // Якщо питань у вікторині менше, беремо всі.
  questionCount: z.int().min(1).max(50),
  secondsPerQuestion: z.int().min(5).max(300),
  shuffleQuestions: z.boolean(),
  shuffleOptions: z.boolean(),
  // Чи бачать учасники імена в рейтингу.
  showNames: z.boolean(),
});

export type OpenSessionInput = z.infer<typeof openSessionSchema>;

export const joinSchema = z.strictObject({
  code: z.string().regex(/^\d{6}$/),
  // \p{Cc} — керівні символи, наприклад переведення рядка.
  name: z
    .string()
    .trim()
    .min(1)
    .max(20)
    .refine((name) => !/\p{Cc}/u.test(name)),
});

export interface JoinReply {
  // Окремий ключ учасника. Він діє лише в цій кімнаті.
  participantKey: string;
}

// Учасник підключається до каналу /guest, де подій пристроїв немає.
export const guestAuthSchema = z.strictObject({ participantKey: z.string().min(1).max(100) });

export const answerSchema = z.strictObject({
  // Відповідь, що запізнилася, не має потрапити до наступного питання.
  questionIndex: z.int().min(0),
  option: z.int().min(0),
});

export const controlSchema = z.strictObject({
  sessionId: z.uuid(),
  command: z.enum([
    "next", // почати або перейти до наступного питання чи підсумку
    "pause",
    "resume",
    "extend", // додати 15 секунд
    "reveal", // завершити питання, не чекаючи на час
    "close",
  ]),
});

export type ControlCommand = z.infer<typeof controlSchema>["command"];

export type Phase =
  | "lobby" // учасники заходять
  | "question" // приймаємо відповіді
  | "reveal" // показуємо правильну відповідь
  | "finished"; // усі питання пройдено

// Скільки лишилося, а не час завершення: годинники пристроїв різні.
export interface TimerState {
  remainingMs: number;
  paused: boolean;
}

export interface Ranked {
  name: string;
  score: number;
  // Однакові бали дають однакове місце.
  place: number;
}

interface QuestionState {
  index: number;
  total: number;
  text: string;
  options: string[];
  // null, коли питання вже завершено.
  timer: TimerState | null;
}

// Питання, на яке учасник не відповів або відповів неправильно.
export interface Mistake {
  text: string;
  // null, якщо відповіді не було.
  answer: string | null;
  correctAnswer: string;
  explanation: string;
}

// Подія session:state для учасника.
export interface GuestState extends Ranked {
  quizName: string;
  phase: Phase;
  participantCount: number;
  question:
    | (QuestionState & {
        // Варіант, який вибрав учасник.
        answer: number | null;
        // Правильну відповідь учасник отримує лише після завершення питання.
        result: { correctOption: number; explanation: string; points: number } | null;
      })
    | null;
  // Найкращі. Порожній, якщо ведучий сховав імена.
  top: Ranked[];
  // Заповнюється лише після останнього питання.
  mistakes: Mistake[];
}

// Подія session:screen для великого екрана. Його бачать усі,
// тому правильної відповіді до завершення питання тут немає.
export interface ScreenState {
  code: string;
  quizName: string;
  phase: Phase;
  // Фігури внизу екрана. Ім'я null, якщо ведучий сховав імена.
  people: { name: string | null; hasAnswered: boolean }[];
  question:
    | (QuestionState & {
        result: { correctOption: number; explanation: string; counts: number[] } | null;
      })
    | null;
  top: Ranked[];
}

// Подія session:state для ведучого.
export interface HostState {
  id: string;
  code: string;
  quizName: string;
  phase: Phase;
  participants: (Ranked & { online: boolean; hasAnswered: boolean })[];
  question:
    | (QuestionState & {
        correctOption: number;
        explanation: string;
        // Скільки учасників вибрали кожен варіант.
        counts: number[];
      })
    | null;
}

export const sessionParamsSchema = z.strictObject({ id: z.uuid() });

export interface SessionListItem {
  id: string;
  name: string;
  createdAt: Date;
  participantCount: number;
}

// Підсумок групи.
export interface SessionSummary {
  id: string;
  name: string;
  createdAt: Date;
  participants: Ranked[];
  // correctCount: скільки учасників відповіли правильно.
  questions: { text: string; correctAnswer: string; correctCount: number }[];
}

export type SessionError =
  | "invalid_data"
  | "forbidden"
  | "session_not_found"
  | "wrong_phase" // команда не підходить до поточного стану
  | "question_closed"
  | "question_paused"
  | "already_answered";

export type SessionReply = { ok: true } | { ok: false; error: SessionError };
