import { randomInt } from "node:crypto";
import {
  SPIN_MS,
  type ControlCommand,
  type GuestWheelState,
  type HostWheelState,
  type ScreenWheelState,
  type SessionReply,
  type SpinState,
} from "@kimnata/shared/sessions";
import { Room, type Participant, type RoomChanged, type RoomInfo } from "./room.ts";

export interface WheelInfo extends RoomInfo {
  // Варіанти на колесі. Порожній список: випадає хтось з учасників.
  options: string[];
}

interface Spin {
  index: number;
  // Знімок: поки колесо крутиться, учасники можуть заходити й виходити.
  items: string[];
  winner: number;
  startedAt: number;
}

// Колесо вибору. Результат визначає сервер, а екрани лише показують анімацію,
// тому на всіх пристроях випадає те саме.
export class WheelRoom extends Room {
  readonly info: WheelInfo;
  readonly #now: () => number;
  readonly #pick: (count: number) => number;
  #spin: Spin | null = null;

  // pick: у тестах замість випадкового числа.
  constructor(
    info: WheelInfo,
    changed: RoomChanged,
    now: () => number = () => performance.now(),
    pick: (count: number) => number = (count) => randomInt(count),
  ) {
    super(changed);
    this.info = info;
    this.#now = now;
    this.#pick = pick;
  }

  get title(): string {
    return "Колесо вибору";
  }

  get isFinished(): boolean {
    return false;
  }

  protected createParticipant(base: Participant): Participant {
    return base;
  }

  control(command: Exclude<ControlCommand, "close">): SessionReply {
    const isSpinning = this.#spin !== null && this.#now() - this.#spin.startedAt < SPIN_MS;
    if (command !== "next" || isSpinning) return { ok: false, error: "wrong_phase" };
    const items = this.#items();
    if (items.length < 2) return { ok: false, error: "not_enough_players" };
    this.#spin = {
      index: (this.#spin?.index ?? -1) + 1,
      items,
      winner: this.#pick(items.length),
      startedAt: this.#now(),
    };
    this.changed();
    return { ok: true };
  }

  stop(): void {}

  hostState(): HostWheelState {
    const { id, code } = this.info;
    return {
      activity: "wheel",
      id,
      code,
      participants: [...this.participants.values()].map(({ name, connections }) => ({
        name,
        online: connections > 0,
      })),
      items: this.#items(),
      spin: this.#spinState(),
    };
  }

  guestState(participantId: string): GuestWheelState {
    const { name } = this.participants.get(participantId)!;
    const spin = this.#spinState();
    return {
      activity: "wheel",
      name,
      participantCount: this.participants.size,
      spin,
      // Імена в кімнаті унікальні, тому порівняти їх досить.
      isMe: this.info.options.length === 0 && spin !== null && spin.items[spin.winner] === name,
    };
  }

  screenState(): ScreenWheelState {
    return {
      activity: "wheel",
      code: this.info.code,
      people: [...this.participants.values()].map(({ name }) => ({ name, hasAnswered: false })),
      items: this.#items(),
      spin: this.#spinState(),
    };
  }

  // Учасника, який вийшов, не вибираємо.
  #items(): string[] {
    if (this.info.options.length > 0) return this.info.options;
    return [...this.participants.values()].filter(({ connections }) => connections > 0).map(({ name }) => name);
  }

  #spinState(): SpinState | null {
    if (!this.#spin) return null;
    const { index, items, winner, startedAt } = this.#spin;
    return { index, items, winner, elapsedMs: Math.round(this.#now() - startedAt) };
  }
}
