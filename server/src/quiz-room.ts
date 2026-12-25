import type { QuizInput } from "@kimnata/shared/quizzes";
import type {
  ControlCommand,
  GuestQuizState,
  HostQuizState,
  Mistake,
  OpenQuizInput,
  Phase,
  Ranked,
  ScreenQuizState,
  SessionReply,
} from "@kimnata/shared/sessions";
import { rankByScore, Room, type Participant, type RoomChanged, type RoomInfo } from "./room.ts";
import { RoundTimer } from "./round-timer.ts";
import { shuffle } from "./shuffle.ts";

type Question = QuizInput["questions"][number];

interface Answer {
  option: number;
  elapsedMs: number;
  // 0, доки питання не завершено.
  points: number;
}

interface Player extends Participant {
  score: number;
  // Ключ: номер питання.
  answers: Map<number, Answer>;
}

export interface SavedAnswer extends Answer {
  participantId: string;
  score: number;
}

export interface QuizInfo extends RoomInfo {
  quizName: string;
  secondsPerQuestion: number;
  showNames: boolean;
}

interface QuizEvents {
  changed: RoomChanged;
  // Питання завершено, відповіді можна записувати.
  revealed(questionIndex: number, answers: SavedAnswer[]): void;
}

const EXTRA_MS = 15_000;
const TOP_SIZE = 5;
const MAX_POINTS = 1000;

// Правильна відповідь дає від 1000 балів (одразу) до 500 (в останню мить).
export function countPoints(isCorrect: boolean, elapsedMs: number, limitMs: number): number {
  if (!isCorrect) return 0;
  return Math.round(MAX_POINTS * (1 - Math.min(elapsedMs / limitMs, 1) / 2));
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
export function prepareQuestions(questions: Question[], input: Omit<OpenQuizInput, "activity">): Question[] {
  const ordered = input.shuffleQuestions ? shuffle(questions) : questions;
  const selected = ordered.slice(0, input.questionCount);
  return input.shuffleOptions ? selected.map(shuffleOptions) : selected;
}

// Правила вікторини без мережі й бази, тому їх легко перевірити тестами.
export class QuizRoom extends Room<Player> {
  readonly info: QuizInfo;
  readonly questions: Question[];
  phase: Phase = "lobby";
  readonly #revealed: QuizEvents["revealed"];
  readonly #timer: RoundTimer;
  #index = -1;

  constructor(info: QuizInfo, questions: Question[], events: QuizEvents, now = () => performance.now()) {
    super(events.changed);
    this.info = info;
    this.questions = questions;
    this.#revealed = events.revealed;
    this.#timer = new RoundTimer(() => this.#reveal(), now);
  }

  get #question(): Question | undefined {
    return this.questions[this.#index];
  }

  get title(): string {
    return this.info.quizName;
  }

  get isFinished(): boolean {
    return this.phase === "finished";
  }

  protected createParticipant(base: Participant): Player {
    return { ...base, score: 0, answers: new Map() };
  }

  answer(participantId: string, questionIndex: number, option: number): SessionReply {
    const question = this.#question;
    if (this.phase !== "question" || !question || questionIndex !== this.#index) {
      return { ok: false, error: "question_closed" };
    }
    if (!this.#timer.isRunning) return { ok: false, error: "question_paused" };
    const elapsedMs = this.#timer.elapsed();
    if (elapsedMs >= this.#timer.limitMs) return { ok: false, error: "question_closed" };
    if (option >= question.options.length) return { ok: false, error: "invalid_data" };

    const { answers } = this.participants.get(participantId)!;
    if (answers.has(questionIndex)) return { ok: false, error: "already_answered" };
    answers.set(questionIndex, { option, elapsedMs: Math.round(elapsedMs), points: 0 });

    // Відповіли всі, тому чекати на таймер немає сенсу.
    if (this.#answeredCount() === this.participants.size) this.#reveal();
    else this.changed(participantId);
    return { ok: true };
  }

  control(command: Exclude<ControlCommand, "close">): SessionReply {
    const isRunning = this.#timer.isRunning;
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
        this.#timer.pause();
        break;
      case "resume":
        if (isRunning) return { ok: false, error: "wrong_phase" };
        this.#timer.resume();
        break;
      case "extend":
        this.#timer.extend(EXTRA_MS);
        break;
      case "reveal":
        this.#reveal();
        return { ok: true };
    }
    this.changed();
    return { ok: true };
  }

  stop(): void {
    this.#timer.pause();
  }

  hostState(): HostQuizState {
    const question = this.#question;
    const { id, code, quizName } = this.info;
    return {
      activity: "quiz",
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

  guestState(participantId: string): GuestQuizState {
    const { participant, place } = this.#rank().find((item) => item.participant.id === participantId)!;
    const question = this.#question;
    const answer = participant.answers.get(this.#index);
    return {
      activity: "quiz",
      name: participant.name,
      score: participant.score,
      place,
      quizName: this.info.quizName,
      phase: this.phase,
      participantCount: this.participants.size,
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

  screenState(): ScreenQuizState {
    const question = this.#question;
    const { code, quizName, showNames } = this.info;
    return {
      activity: "quiz",
      code,
      quizName,
      phase: this.phase,
      // За порядком входу, щоб фігури не міняли місць після кожного питання.
      people: [...this.participants.values()].map(({ name, answers }) => ({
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

  #mistakes({ answers }: Player): Mistake[] {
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
      timer: this.phase === "question" ? this.#timer.state() : null,
    };
  }

  #rank(): { participant: Player; place: number }[] {
    return rankByScore(this.participants.values());
  }

  #countAnswers(question: Question): number[] {
    const counts = question.options.map(() => 0);
    for (const { answers } of this.participants.values()) {
      const answer = answers.get(this.#index);
      if (answer) counts[answer.option]!++;
    }
    return counts;
  }

  #answeredCount(): number {
    return [...this.participants.values()].filter(({ answers }) => answers.has(this.#index)).length;
  }

  #next(): void {
    this.#index++;
    if (this.#question) {
      this.phase = "question";
      this.#timer.start(this.info.secondsPerQuestion * 1000);
    } else {
      this.phase = "finished";
    }
    this.changed();
  }

  // Завершує питання: рахує бали й відкриває правильну відповідь.
  #reveal(): void {
    this.#timer.pause();
    this.phase = "reveal";
    const { correctOption } = this.#question!;
    const saved: SavedAnswer[] = [];
    for (const participant of this.participants.values()) {
      const answer = participant.answers.get(this.#index);
      if (!answer) continue;
      answer.points = countPoints(answer.option === correctOption, answer.elapsedMs, this.#timer.limitMs);
      participant.score += answer.points;
      saved.push({ ...answer, participantId: participant.id, score: participant.score });
    }
    this.changed();
    this.#revealed(this.#index, saved);
  }
}
