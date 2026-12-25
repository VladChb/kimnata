import type { BoardChange } from "@kimnata/shared/board";
import type {
  ControlCommand,
  DrawingPhase,
  GuestDrawingState,
  HostDrawingState,
  Ranked,
  RoundState,
  ScreenDrawingState,
  SessionReply,
} from "@kimnata/shared/sessions";
import { DrawingBoard, type BoardOwner } from "./drawing-board.ts";
import { rankByScore, Room, type Participant, type RoomChanged, type RoomInfo } from "./room.ts";
import { RoundTimer } from "./round-timer.ts";
import { shuffle } from "./shuffle.ts";
import { WORDS } from "./words.ts";

interface Player extends Participant {
  score: number;
}

export interface DrawingInfo extends RoomInfo {
  // Скільки разів малює кожен учасник.
  laps: number;
}

// Завершений раунд, який треба записати в базу.
export interface SavedRound {
  index: number;
  drawerId: string;
  word: string;
  guessedCount: number;
  // Нові бали всіх, хто їх отримав у цьому раунді.
  scores: { participantId: string; score: number }[];
}

interface DrawingEvents {
  changed: RoomChanged;
  drew: (change: BoardChange) => void;
  roundEnded: (round: SavedRound) => void;
}

interface Round {
  index: number;
  drawerId: string;
  word: string;
  // Хто вже вгадав і скільки балів отримав.
  guessed: Map<string, number>;
  // Скільки здогадок надіслав кожен. Перебирати всі слова підряд не вийде.
  attempts: Map<string, number>;
}

const ROUND_MS = 80_000;
const EXTRA_MS = 15_000;
const DRAWER_POINTS = 25;
const MAX_ATTEMPTS = 30;
const TOP_SIZE = 5;

// Однакові для порівняння: регістр, зайві пробіли, «е» та «є», апостроф.
export function normalizeGuess(text: string): string {
  return text
    .toLowerCase()
    .replaceAll("є", "е")
    .replace(/['’ʼ`]/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

// Хто вгадав одразу, отримує 100 балів, а в останню мить — 50.
export function guessPoints(elapsedMs: number, limitMs: number): number {
  return Math.round(100 * (1 - Math.min(elapsedMs / limitMs, 1) / 2));
}

// «Вгадай малюнок»: учасники малюють по черзі, решта вгадує слово.
// Слово й перевірка відповідей є лише на сервері.
export class DrawingGameRoom extends Room<Player> implements BoardOwner {
  readonly info: DrawingInfo;
  readonly board: DrawingBoard;
  readonly allowsNotes = false;
  phase: DrawingPhase = "lobby";
  readonly #roundEnded: DrawingEvents["roundEnded"];
  readonly #timer: RoundTimer;
  readonly #drawerGraceMs: number;
  // Черга тих, хто малює. Хто зайшов посеред гри, стає в кінець.
  #queue: string[] = [];
  #round: Round | undefined;
  // Слова без повторів. Коли закінчаться, перемішуємо знову.
  #words: string[] = [];
  #graceTimer: NodeJS.Timeout | undefined;

  // drawerGraceMs: скільки чекаємо, якщо той, хто малює, втратив зв'язок.
  // Перезавантаження сторінки не має завершувати раунд.
  constructor(info: DrawingInfo, events: DrawingEvents, now = () => performance.now(), drawerGraceMs = 10_000) {
    super(events.changed);
    this.info = info;
    this.board = new DrawingBoard(events.drew);
    this.#roundEnded = events.roundEnded;
    this.#timer = new RoundTimer(() => this.#end(), now);
    this.#drawerGraceMs = drawerGraceMs;
  }

  get title(): string {
    return "Вгадай малюнок";
  }

  get isFinished(): boolean {
    return this.phase === "finished";
  }

  protected createParticipant(base: Participant): Player {
    return { ...base, score: 0 };
  }

  override add(id: string, name: string): void {
    if (this.phase !== "lobby") this.#queue.push(id);
    super.add(id, name);
  }

  override connected(id: string): void {
    if (id === this.#round?.drawerId) clearTimeout(this.#graceTimer);
    super.connected(id);
  }

  override disconnected(id: string): void {
    super.disconnected(id);
    const player = this.participants.get(id)!;
    if (this.phase === "drawing" && id === this.#round?.drawerId && player.connections === 0) {
      clearTimeout(this.#graceTimer);
      this.#graceTimer = setTimeout(() => this.#end(), this.#drawerGraceMs);
    }
  }

  // Малювати може лише той, чия черга, і лише поки йде раунд.
  canDraw(author: string): boolean {
    return this.phase === "drawing" && this.#timer.isRunning && author === this.#round?.drawerId;
  }

  guess(participantId: string, roundIndex: number, text: string): SessionReply {
    const round = this.#round;
    if (this.phase !== "drawing" || !round || roundIndex !== round.index) {
      return { ok: false, error: "question_closed" };
    }
    if (!this.#timer.isRunning) return { ok: false, error: "question_paused" };
    if (participantId === round.drawerId) return { ok: false, error: "forbidden" };
    if (round.guessed.has(participantId)) return { ok: false, error: "already_answered" };
    const attempts = (round.attempts.get(participantId) ?? 0) + 1;
    round.attempts.set(participantId, attempts);
    if (attempts > MAX_ATTEMPTS) return { ok: false, error: "too_many_events" };
    // Неправильну здогадку не бачить ніхто, тому підглянути чужі не вийде.
    if (normalizeGuess(text) !== normalizeGuess(round.word)) return { ok: false, error: "wrong_guess" };

    const points = guessPoints(this.#timer.elapsed(), this.#timer.limitMs);
    round.guessed.set(participantId, points);
    this.participants.get(participantId)!.score += points;
    this.participants.get(round.drawerId)!.score += DRAWER_POINTS;

    if (this.#everyoneGuessed(round)) this.#end();
    else this.changed();
    return { ok: true };
  }

  control(command: Exclude<ControlCommand, "close">): SessionReply {
    if (command === "next") {
      if (this.phase === "drawing" || this.phase === "finished") return { ok: false, error: "wrong_phase" };
      if (this.phase === "lobby") {
        if (this.participants.size < 2) return { ok: false, error: "not_enough_players" };
        const ids = [...this.participants.keys()];
        this.#queue = Array.from({ length: this.info.laps }, () => ids).flat();
      }
      this.#next();
      return { ok: true };
    }

    if (this.phase !== "drawing") return { ok: false, error: "wrong_phase" };
    switch (command) {
      case "pause":
        if (!this.#timer.isRunning) return { ok: false, error: "wrong_phase" };
        this.#timer.pause();
        break;
      case "resume":
        if (this.#timer.isRunning) return { ok: false, error: "wrong_phase" };
        this.#timer.resume();
        break;
      case "extend":
        this.#timer.extend(EXTRA_MS);
        break;
      case "reveal":
        this.#end();
        return { ok: true };
    }
    this.changed();
    return { ok: true };
  }

  stop(): void {
    this.#timer.pause();
    clearTimeout(this.#graceTimer);
  }

  hostState(): HostDrawingState {
    const { id, code } = this.info;
    return {
      activity: "drawing",
      id,
      code,
      phase: this.phase,
      participants: rankByScore(this.participants.values()).map(({ participant, place }) => ({
        name: participant.name,
        score: participant.score,
        place,
        online: participant.connections > 0,
        hasAnswered: this.#round?.guessed.has(participant.id) ?? false,
        isDrawer: this.#isDrawing(participant.id),
      })),
      round: this.#roundState(false),
    };
  }

  guestState(participantId: string): GuestDrawingState {
    const { participant, place } = rankByScore(this.participants.values()).find(
      (item) => item.participant.id === participantId,
    )!;
    const round = this.#roundState(this.#isDrawing(participantId));
    return {
      activity: "drawing",
      name: participant.name,
      score: participant.score,
      place,
      phase: this.phase,
      participantCount: this.participants.size,
      round: round && {
        ...round,
        // І після раунду: той, хто малював, бачить, скільки людей вгадали.
        isDrawer: this.#round!.drawerId === participantId,
        hasGuessed: this.#round!.guessed.has(participantId),
        points: this.#round!.guessed.get(participantId) ?? 0,
      },
      top: this.#top(),
    };
  }

  screenState(): ScreenDrawingState {
    return {
      activity: "drawing",
      code: this.info.code,
      phase: this.phase,
      people: [...this.participants.values()].map(({ id, name }) => ({
        name,
        hasAnswered: this.#round?.guessed.has(id) ?? false,
      })),
      round: this.#roundState(false),
      top: this.#top(),
    };
  }

  #isDrawing(participantId: string): boolean {
    return this.phase === "drawing" && this.#round?.drawerId === participantId;
  }

  // showWord: стан для того, хто малює. Після раунду слово бачать усі.
  #roundState(showWord: boolean): RoundState | null {
    const round = this.#round;
    if (!round || this.phase === "finished") return null;
    return {
      index: round.index,
      total: this.#queue.length,
      drawer: this.participants.get(round.drawerId)!.name,
      timer: this.phase === "drawing" ? this.#timer.state() : null,
      word: showWord || this.phase === "reveal" ? round.word : null,
      guessedCount: round.guessed.size,
    };
  }

  #top(): Ranked[] {
    return rankByScore(this.participants.values())
      .slice(0, TOP_SIZE)
      .map(({ participant: { name, score }, place }) => ({ name, score, place }));
  }

  // Усі, хто на зв'язку, крім того, хто малює, уже вгадали.
  #everyoneGuessed(round: Round): boolean {
    return [...this.participants.values()].every(
      ({ id, connections }) => id === round.drawerId || connections === 0 || round.guessed.has(id),
    );
  }

  #nextWord(): string {
    if (this.#words.length === 0) this.#words = shuffle(WORDS);
    return this.#words.pop()!;
  }

  #next(): void {
    // Хто вийшов, пропускає свою чергу.
    let index = (this.#round?.index ?? -1) + 1;
    while (index < this.#queue.length && !this.participants.get(this.#queue[index]!)?.connections) index++;
    const drawerId = this.#queue[index];
    this.board.clear();
    if (drawerId === undefined) {
      this.phase = "finished";
      this.changed();
      return;
    }
    this.#round = {
      index,
      drawerId,
      word: this.#nextWord(),
      guessed: new Map(),
      attempts: new Map(),
    };
    this.phase = "drawing";
    this.#timer.start(ROUND_MS);
    this.changed();
  }

  // Завершує раунд: слово бачать усі, малюнок лишається до наступного раунду.
  #end(): void {
    const round = this.#round;
    if (this.phase !== "drawing" || !round) return;
    this.#timer.pause();
    clearTimeout(this.#graceTimer);
    this.phase = "reveal";
    this.changed();
    const scored = [...round.guessed.keys(), ...(round.guessed.size > 0 ? [round.drawerId] : [])];
    this.#roundEnded({
      index: round.index,
      drawerId: round.drawerId,
      word: round.word,
      guessedCount: round.guessed.size,
      scores: scored.map((id) => ({ participantId: id, score: this.participants.get(id)!.score })),
    });
  }
}
