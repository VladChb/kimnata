import { randomInt } from "node:crypto";
import type { QuizInput } from "@kimnata/shared/quizzes";
import type {
  ControlCommand,
  GuestState,
  HostState,
  Mistake,
  OpenSessionInput,
  Phase,
  Ranked,
  ScreenState,
  SessionReply,
  TimerState,
} from "@kimnata/shared/sessions";

type Question = QuizInput["questions"][number];

interface Answer {
  option: number;
  elapsedMs: number;
  // 0, доки питання не завершено.
  points: number;
}

interface Participant {
  id: string;
  name: string;
  score: number;
  // Скільки вкладок відкрито. 0 означає, що учасник офлайн.
  connections: number;
  // Ключ: номер питання.
  answers: Map<number, Answer>;
}

export interface SavedAnswer extends Answer {
  participantId: string;
  score: number;
}

export interface RoomInfo {
  id: string;
  code: string;
  userId: string;
  quizName: string;
  secondsPerQuestion: number;
  showNames: boolean;
}

interface RoomEvents {
  // participantId: стан змінився лише в нього, інші учасники нового не побачать.
  changed(participantId?: string): void;
  // Питання завершено, відповіді можна записувати.
  revealed(questionIndex: number, answers: SavedAnswer[]): void;
}

const EXTRA_MS = 15_000;
const TOP_SIZE = 5;
export const MAX_PARTICIPANTS = 100;
const MAX_POINTS = 1000;

// Правильна відповідь дає від 1000 балів (одразу) до 500 (в останню мить).
export function countPoints(isCorrect: boolean, elapsedMs: number, limitMs: number): number {
  if (!isCorrect) return 0;
  return Math.round(MAX_POINTS * (1 - Math.min(elapsedMs / limitMs, 1) / 2));
}

// Тасування Фішера — Єйтса: усі порядки однаково ймовірні.
function shuffle<T>(items: readonly T[]): T[] {
  const result = [...items];
  for (let i = result.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [result[i], result[j]] = [result[j]!, result[i]!];
  }
  return result;
}

function shuffleOptions(question: Question): Question {
  const order = shuffle(question.options.map((_, index) => index));
  return {
    ...question,
    options: order.map((index) => question.options[index]!),
    correctOption: order.indexOf(question.correctOption),
  };
}

// Готує питання для гри. Оригінал вікторини не змінюється.
export function prepareQuestions(questions: Question[], input: OpenSessionInput): Question[] {
  const ordered = input.shuffleQuestions ? shuffle(questions) : questions;
  const selected = ordered.slice(0, input.questionCount);
  return input.shuffleOptions ? selected.map(shuffleOptions) : selected;
}

// Правила вікторини без мережі й бази, тому їх легко перевірити тестами.
export class QuizRoom {
  readonly info: RoomInfo;
  readonly questions: Question[];
  phase: Phase = "lobby";
  readonly #participants = new Map<string, Participant>();
  readonly #events: RoomEvents;
  readonly #now: () => number;
  #index = -1;
  #timer: NodeJS.Timeout | undefined;
  #limitMs = 0;
  // Час питання рахуємо частинами, бо пауза його зупиняє.
  #elapsedMs = 0;
  // Коли таймер пішов востаннє. null під час паузи.
  #runningSince: number | null = null;

  // performance.now() не змінюється, якщо на сервері переведуть годинник.
  constructor(info: RoomInfo, questions: Question[], events: RoomEvents, now = () => performance.now()) {
    this.info = info;
    this.questions = questions;
    this.#events = events;
    this.#now = now;
  }

  get #question(): Question | undefined {
    return this.questions[this.#index];
  }

  get isFull(): boolean {
    return this.#participants.size >= MAX_PARTICIPANTS;
  }

  hasName(name: string): boolean {
    const wanted = name.toLowerCase();
    return [...this.#participants.values()].some((item) => item.name.toLowerCase() === wanted);
  }

  add(id: string, name: string): void {
    this.#participants.set(id, { id, name, score: 0, connections: 0, answers: new Map() });
    this.#events.changed();
  }

  // Лише якщо учасника не вдалося записати в базу.
  remove(id: string): void {
    this.#participants.delete(id);
    this.#events.changed();
  }

  connected(id: string): void {
    this.#participants.get(id)!.connections++;
    this.#events.changed(id);
  }

  disconnected(id: string): void {
    this.#participants.get(id)!.connections--;
    this.#events.changed(id);
  }

  answer(participantId: string, questionIndex: number, option: number): SessionReply {
    const question = this.#question;
    if (this.phase !== "question" || !question || questionIndex !== this.#index) {
      return { ok: false, error: "question_closed" };
    }
    if (this.#runningSince === null) return { ok: false, error: "question_paused" };
    const elapsedMs = this.#elapsed();
    if (elapsedMs >= this.#limitMs) return { ok: false, error: "question_closed" };
    if (option >= question.options.length) return { ok: false, error: "invalid_data" };

    const { answers } = this.#participants.get(participantId)!;
    if (answers.has(questionIndex)) return { ok: false, error: "already_answered" };
    answers.set(questionIndex, { option, elapsedMs: Math.round(elapsedMs), points: 0 });

    // Відповіли всі, тому чекати на таймер немає сенсу.
    if (this.#answeredCount() === this.#participants.size) this.#reveal();
    else this.#events.changed(participantId);
    return { ok: true };
  }

  // Закриває кімнату той, хто нею керує (sessions.ts), тому close тут немає.
  control(command: Exclude<ControlCommand, "close">): SessionReply {
    const isRunning = this.#runningSince !== null;
    if (command === "next") {
      // Під час питання «далі» не діє, тому подвійне натискання нічого не пропустить.
      if (this.phase === "question" || this.phase === "finished") return { ok: false, error: "wrong_phase" };
      this.#next();
      return { ok: true };
    }

    if (this.phase !== "question") return { ok: false, error: "wrong_phase" };
    switch (command) {
      case "pause":
        if (!isRunning) return { ok: false, error: "wrong_phase" };
        this.#stopTimer();
        break;
      case "resume":
        if (isRunning) return { ok: false, error: "wrong_phase" };
        this.#startTimer();
        break;
      case "extend":
        this.#limitMs += EXTRA_MS;
        if (isRunning) this.#startTimer();
        break;
      case "reveal":
        this.#reveal();
        return { ok: true };
    }
    this.#events.changed();
    return { ok: true };
  }

  // Зупиняє таймер, коли кімнату закривають.
  stop(): void {
    clearTimeout(this.#timer);
  }

  hostState(): HostState {
    const question = this.#question;
    const { id, code, quizName } = this.info;
    return {
      id,
      code,
      quizName,
      phase: this.phase,
      participants: this.#rank().map(({ participant, place }) => ({
        name: participant.name,
        score: participant.score,
        place,
        online: participant.connections > 0,
        hasAnswered: participant.answers.has(this.#index),
      })),
      question:
        question && this.phase !== "finished"
          ? { ...this.#questionState(question), ...question, counts: this.#countAnswers(question) }
          : null,
    };
  }

  guestState(participantId: string): GuestState {
    const { participant, place } = this.#rank().find((item) => item.participant.id === participantId)!;
    const question = this.#question;
    const answer = participant.answers.get(this.#index);
    return {
      name: participant.name,
      score: participant.score,
      place,
      quizName: this.info.quizName,
      phase: this.phase,
      participantCount: this.#participants.size,
      question:
        question && this.phase !== "finished"
          ? {
              // Поля перелічено вручну: з «...question» до учасника потрапила б відповідь.
              ...this.#questionState(question),
              answer: answer?.option ?? null,
              result:
                this.phase === "reveal"
                  ? {
                      correctOption: question.correctOption,
                      explanation: question.explanation,
                      points: answer?.points ?? 0,
                    }
                  : null,
            }
          : null,
      top: this.#top(),
      mistakes: this.phase === "finished" ? this.#mistakes(participant) : [],
    };
  }

  screenState(): ScreenState {
    const question = this.#question;
    const { code, quizName, showNames } = this.info;
    return {
      code,
      quizName,
      phase: this.phase,
      // За порядком входу, щоб фігури не міняли місць після кожного питання.
      people: [...this.#participants.values()].map(({ name, answers }) => ({
        name: showNames ? name : null,
        hasAnswered: answers.has(this.#index),
      })),
      question:
        question && this.phase !== "finished"
          ? {
              ...this.#questionState(question),
              result:
                this.phase === "reveal"
                  ? {
                      correctOption: question.correctOption,
                      explanation: question.explanation,
                      counts: this.#countAnswers(question),
                    }
                  : null,
            }
          : null,
      top: this.#top(),
    };
  }

  #top(): Ranked[] {
    if (!this.info.showNames) return [];
    return this.#rank()
      .slice(0, TOP_SIZE)
      .map(({ participant: { name, score }, place }) => ({ name, score, place }));
  }

  #mistakes({ answers }: Participant): Mistake[] {
    return this.questions.flatMap(({ text, options, correctOption, explanation }, index) => {
      const option = answers.get(index)?.option;
      if (option === correctOption) return [];
      const answer = option === undefined ? null : options[option]!;
      return [{ text, answer, correctAnswer: options[correctOption]!, explanation }];
    });
  }

  #questionState(question: Question) {
    return {
      index: this.#index,
      total: this.questions.length,
      text: question.text,
      options: question.options,
      timer: this.phase === "question" ? this.#timerState() : null,
    };
  }

  #timerState(): TimerState {
    return {
      remainingMs: Math.max(0, Math.round(this.#limitMs - this.#elapsed())),
      paused: this.#runningSince === null,
    };
  }

  #rank(): { participant: Participant; place: number }[] {
    const sorted = [...this.#participants.values()].sort((a, b) => b.score - a.score);
    return sorted.map((participant) => ({
      participant,
      place: 1 + sorted.findIndex((other) => other.score === participant.score),
    }));
  }

  #countAnswers(question: Question): number[] {
    const counts = question.options.map(() => 0);
    for (const { answers } of this.#participants.values()) {
      const answer = answers.get(this.#index);
      if (answer) counts[answer.option]!++;
    }
    return counts;
  }

  #answeredCount(): number {
    return [...this.#participants.values()].filter(({ answers }) => answers.has(this.#index)).length;
  }

  #elapsed(): number {
    return this.#elapsedMs + (this.#runningSince === null ? 0 : this.#now() - this.#runningSince);
  }

  #startTimer(): void {
    this.#stopTimer();
    this.#runningSince = this.#now();
    this.#timer = setTimeout(() => this.#reveal(), Math.max(0, this.#limitMs - this.#elapsedMs));
  }

  #stopTimer(): void {
    clearTimeout(this.#timer);
    this.#elapsedMs = this.#elapsed();
    this.#runningSince = null;
  }

  #next(): void {
    this.#index++;
    if (this.#question) {
      this.phase = "question";
      this.#elapsedMs = 0;
      this.#limitMs = this.info.secondsPerQuestion * 1000;
      this.#startTimer();
    } else {
      this.phase = "finished";
    }
    this.#events.changed();
  }

  // Завершує питання: рахує бали й відкриває правильну відповідь.
  #reveal(): void {
    this.#stopTimer();
    this.phase = "reveal";
    const { correctOption } = this.#question!;
    const saved: SavedAnswer[] = [];
    for (const participant of this.#participants.values()) {
      const answer = participant.answers.get(this.#index);
      if (!answer) continue;
      answer.points = countPoints(answer.option === correctOption, answer.elapsedMs, this.#limitMs);
      participant.score += answer.points;
      saved.push({ ...answer, participantId: participant.id, score: participant.score });
    }
    this.#events.changed();
    this.#events.revealed(this.#index, saved);
  }
}
