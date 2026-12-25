import type {
  ControlCommand,
  GuestPollState,
  HostPollState,
  PollInput,
  PollState,
  ScreenPollState,
  SessionReply,
} from "@kimnata/shared/sessions";
import { Room, type Participant, type RoomChanged, type RoomInfo } from "./room.ts";

interface Poll extends PollInput {
  index: number;
  isOpen: boolean;
  // Ключ: номер учасника, значення: вибраний варіант.
  votes: Map<string, number>;
}

// Без імен: хто за що голосував, не записуємо.
export interface SavedPoll extends PollInput {
  index: number;
  counts: number[];
}

// Правила голосування: кілька голосувань поспіль, голос можна змінити,
// а розподіл голосів видно лише після завершення.
export class PollRoom extends Room {
  readonly info: RoomInfo;
  readonly #finished: (poll: SavedPoll) => void;
  // Останнє голосування. null, доки ведучий не поставив першого.
  #poll: Poll | null = null;

  constructor(info: RoomInfo, changed: RoomChanged, finished: (poll: SavedPoll) => void) {
    super(changed);
    this.info = info;
    this.#finished = finished;
  }

  get title(): string {
    return "Голосування";
  }

  // Ведучий завжди може поставити ще одне питання, доки не закриє кімнату.
  get isFinished(): boolean {
    return false;
  }

  protected createParticipant(base: Participant): Participant {
    return base;
  }

  start({ text, options }: PollInput): SessionReply {
    if (this.#poll?.isOpen) return { ok: false, error: "wrong_phase" };
    this.#poll = { index: (this.#poll?.index ?? -1) + 1, text, options, isOpen: true, votes: new Map() };
    this.changed();
    return { ok: true };
  }

  vote(participantId: string, pollIndex: number, option: number): SessionReply {
    const poll = this.#poll;
    if (!poll?.isOpen || pollIndex !== poll.index) return { ok: false, error: "poll_closed" };
    if (option >= poll.options.length) return { ok: false, error: "invalid_data" };
    // Map має одне значення на учасника, тому новий голос замінює попередній.
    poll.votes.set(participantId, option);
    this.changed(participantId);
    return { ok: true };
  }

  control(command: Exclude<ControlCommand, "close">): SessionReply {
    const poll = this.#poll;
    // Таймера й черги питань тут немає, тому діє лише завершення.
    if (command !== "reveal" || !poll?.isOpen) return { ok: false, error: "wrong_phase" };
    poll.isOpen = false;
    this.changed();
    this.#finished({ index: poll.index, text: poll.text, options: poll.options, counts: this.#count(poll) });
    return { ok: true };
  }

  stop(): void {}

  hostState(): HostPollState {
    const { id, code } = this.info;
    return {
      activity: "poll",
      id,
      code,
      participants: [...this.participants.values()].map((participant) => ({
        name: participant.name,
        online: participant.connections > 0,
        hasAnswered: this.#hasVoted(participant),
      })),
      poll: this.#pollState(),
    };
  }

  guestState(participantId: string): GuestPollState {
    const poll = this.#pollState();
    return {
      activity: "poll",
      name: this.participants.get(participantId)!.name,
      participantCount: this.participants.size,
      poll: poll && { ...poll, vote: this.#poll?.votes.get(participantId) ?? null },
    };
  }

  screenState(): ScreenPollState {
    return {
      activity: "poll",
      code: this.info.code,
      people: [...this.participants.values()].map((participant) => ({
        name: participant.name,
        hasAnswered: this.#hasVoted(participant),
      })),
      poll: this.#pollState(),
    };
  }

  #hasVoted({ id }: Participant): boolean {
    return this.#poll?.votes.has(id) ?? false;
  }

  #pollState(): PollState | null {
    const poll = this.#poll;
    if (!poll) return null;
    const { index, text, options, isOpen } = poll;
    // До завершення розподілу не бачить навіть ведучий: інакше за тим,
    // який стовпчик виріс, було б видно, хто саме щойно проголосував.
    return { index, text, options, counts: isOpen ? null : this.#count(poll) };
  }

  #count(poll: Poll): number[] {
    const counts = poll.options.map(() => 0);
    for (const option of poll.votes.values()) counts[option]!++;
    return counts;
  }
}
