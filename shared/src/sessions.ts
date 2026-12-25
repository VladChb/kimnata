import { z } from "zod";
import { optionsSchema, questionTextSchema } from "./quizzes.ts";

export type Activity = "quiz" | "poll" | "board" | "drawing";

// Налаштування вікторини, яку відкриває ведучий.
const openQuizSchema = z.strictObject({
  activity: z.literal("quiz"),
  quizId: z.uuid(),
  // Якщо питань у вікторині менше, беремо всі.
  questionCount: z.int().min(1).max(50),
  secondsPerQuestion: z.int().min(5).max(300),
  shuffleQuestions: z.boolean(),
  shuffleOptions: z.boolean(),
  // Чи бачать учасники імена в рейтингу.
  showNames: z.boolean(),
});

// За полем activity схема сама вибирає, які ще поля потрібні.
// Питання голосування ведучий пише вже в кімнаті, а дошка спершу порожня.
export const openSessionSchema = z.discriminatedUnion("activity", [
  openQuizSchema,
  z.strictObject({ activity: z.literal("poll") }),
  z.strictObject({ activity: z.literal("board") }),
  // «Вгадай малюнок»: скільки разів малює кожен учасник.
  z.strictObject({ activity: z.literal("drawing"), laps: z.int().min(1).max(2) }),
]);

export type OpenQuizInput = z.infer<typeof openQuizSchema>;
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

// Здогадка у «Вгадай малюнок». Перевіряє її лише сервер.
export const guessSchema = z.strictObject({
  // Здогадка, що запізнилася, не має потрапити до наступного раунду.
  roundIndex: z.int().min(0),
  text: z
    .string()
    .trim()
    .min(1)
    .max(40)
    .refine((text) => !/\p{Cc}/u.test(text)),
});

const pollSchema = z.strictObject({ text: questionTextSchema, options: optionsSchema });

export type PollInput = z.infer<typeof pollSchema>;

// Ведучий починає голосування.
export const pollStartSchema = pollSchema.extend({ sessionId: z.uuid() });

export const voteSchema = z.strictObject({
  // Голос, що запізнився, не має потрапити до наступного голосування.
  pollIndex: z.int().min(0),
  option: z.int().min(0),
});

export const controlSchema = z.strictObject({
  sessionId: z.uuid(),
  command: z.enum([
    "next", // почати або перейти до наступного питання чи підсумку
    "pause",
    "resume",
    "extend", // додати 15 секунд
    "reveal", // завершити питання, не чекаючи на час, або голосування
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

// Стан учасника вікторини.
export interface GuestQuizState extends Ranked {
  activity: "quiz";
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

// Вікторина на великому екрані. Його бачать усі,
// тому правильної відповіді до завершення питання тут немає.
export interface ScreenQuizState {
  activity: "quiz";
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

// Вікторина для ведучого.
export interface HostQuizState {
  activity: "quiz";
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

export interface PollState {
  index: number;
  text: string;
  options: string[];
  // Скільки голосів отримав кожен варіант. null, доки голосування відкрите.
  counts: number[] | null;
}

export interface GuestPollState {
  activity: "poll";
  name: string;
  participantCount: number;
  // vote: варіант, який вибрав учасник.
  poll: (PollState & { vote: number | null }) | null;
}

// hasAnswered показує, що людина проголосувала, але не за що саме.
export interface ScreenPollState {
  activity: "poll";
  code: string;
  people: { name: string; hasAnswered: boolean }[];
  poll: PollState | null;
}

export interface HostPollState {
  activity: "poll";
  id: string;
  code: string;
  participants: { name: string; online: boolean; hasAnswered: boolean }[];
  poll: PollState | null;
}

// Малюнок у стан не входить: він приходить окремими подіями board:snapshot і board:change.
export interface GuestBoardState {
  activity: "board";
  name: string;
  participantCount: number;
}

export interface ScreenBoardState {
  activity: "board";
  code: string;
  people: { name: string; hasAnswered: boolean }[];
}

export interface HostBoardState {
  activity: "board";
  id: string;
  code: string;
  participants: { name: string; online: boolean }[];
}

export type DrawingPhase =
  | "lobby" // учасники заходять
  | "drawing" // один малює, решта вгадує
  | "reveal" // раунд завершено, слово бачать усі
  | "finished"; // усі намалювали

// Раунд «Вгадай малюнок». Малюнок приходить подіями дошки.
export interface RoundState {
  index: number;
  // Може зрости, якщо хтось зайде посеред гри.
  total: number;
  drawer: string;
  // null, коли раунд уже завершено.
  timer: TimerState | null;
  // Слово до кінця раунду бачить лише той, хто малює. Решта отримує null.
  word: string | null;
  guessedCount: number;
}

export interface GuestDrawingState extends Ranked {
  activity: "drawing";
  phase: DrawingPhase;
  participantCount: number;
  round:
    | (RoundState & {
        isDrawer: boolean;
        hasGuessed: boolean;
        // Скільки балів учасник отримав у цьому раунді.
        points: number;
      })
    | null;
  top: Ranked[];
}

// Великий екран бачать усі, тому слова тут до кінця раунду немає.
export interface ScreenDrawingState {
  activity: "drawing";
  code: string;
  phase: DrawingPhase;
  // hasAnswered: учасник уже вгадав у цьому раунді.
  people: { name: string; hasAnswered: boolean }[];
  round: RoundState | null;
  top: Ranked[];
}

// Ведучий теж не бачить слова до кінця раунду: його екран часто бачить уся група.
export interface HostDrawingState {
  activity: "drawing";
  id: string;
  code: string;
  phase: DrawingPhase;
  participants: (Ranked & { online: boolean; hasAnswered: boolean; isDrawer: boolean })[];
  round: RoundState | null;
}

// Подія session:state для учасника.
export type GuestState = GuestQuizState | GuestPollState | GuestBoardState | GuestDrawingState;
// Подія session:screen для великого екрана.
export type ScreenState = ScreenQuizState | ScreenPollState | ScreenBoardState | ScreenDrawingState;
// Подія session:state для ведучого.
export type HostState = HostQuizState | HostPollState | HostBoardState | HostDrawingState;

export const sessionParamsSchema = z.strictObject({ id: z.uuid() });

export interface SessionListItem {
  id: string;
  activity: Activity;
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

// Завершене голосування.
export interface PollResult {
  text: string;
  options: string[];
  counts: number[];
}

// Завершена гра «Вгадай малюнок».
export interface DrawingResult {
  participants: Ranked[];
  // guessedCount: скільки учасників вгадали слово.
  rounds: { drawer: string; word: string; guessedCount: number }[];
}

export type SessionError =
  | "invalid_data"
  | "forbidden"
  | "session_not_found"
  | "wrong_phase" // команда не підходить до поточного стану
  | "question_closed"
  | "question_paused"
  | "already_answered"
  | "poll_closed"
  | "wrong_activity" // наприклад, відповідь вікторини в кімнаті голосування
  | "board_full" // на дошці забагато ліній або лінія задовга
  | "nothing_to_undo"
  | "too_many_events"
  | "not_enough_players" // для «Вгадай малюнок» потрібно щонайменше двоє
  | "wrong_guess";

export type SessionReply = { ok: true } | { ok: false; error: SessionError };
