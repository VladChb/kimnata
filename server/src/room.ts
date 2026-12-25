import type { ControlCommand, GuestState, HostState, ScreenState, SessionReply } from "@kimnata/shared/sessions";

export interface RoomInfo {
  id: string;
  code: string;
  userId: string;
}

export interface Participant {
  id: string;
  name: string;
  // Скільки вкладок відкрито. 0 означає, що учасник офлайн.
  connections: number;
}

// participantId: стан змінився лише в нього, інші учасники нового не побачать.
export type RoomChanged = (participantId?: string) => void;

export const MAX_PARTICIPANTS = 100;

// Від більшого рахунку до меншого. Однакові бали дають однакове місце.
export function rankByScore<P extends Participant & { score: number }>(
  items: Iterable<P>,
): { participant: P; place: number }[] {
  const sorted = [...items].sort((a, b) => b.score - a.score);
  return sorted.map((participant) => ({
    participant,
    place: 1 + sorted.findIndex((other) => other.score === participant.score),
  }));
}

// Спільне для всіх активностей: хто в кімнаті й хто на зв'язку. Правила кожної
// активності описує клас-нащадок, тому ні мережа, ні база про них не знають.
// P — учасник. Активність може додати до нього свої дані, наприклад бали.
export abstract class Room<P extends Participant = Participant> {
  abstract readonly info: RoomInfo;
  // За порядком входу.
  protected readonly participants = new Map<string, P>();
  protected readonly changed: RoomChanged;

  constructor(changed: RoomChanged) {
    this.changed = changed;
  }

  // Назва для списку минулих ігор.
  abstract get title(): string;
  // Завершена кімната не приймає учасників і не заважає відкрити нову.
  abstract get isFinished(): boolean;
  protected abstract createParticipant(base: Participant): P;

  // Закриває кімнату той, хто нею керує (sessions.ts), тому close тут немає.
  abstract control(command: Exclude<ControlCommand, "close">): SessionReply;
  // Зупиняє таймери, коли кімнату закривають.
  abstract stop(): void;

  abstract hostState(): HostState;
  abstract guestState(participantId: string): GuestState;
  abstract screenState(): ScreenState;

  get isFull(): boolean {
    return this.participants.size >= MAX_PARTICIPANTS;
  }

  hasName(name: string): boolean {
    const wanted = name.toLowerCase();
    return [...this.participants.values()].some((item) => item.name.toLowerCase() === wanted);
  }

  add(id: string, name: string): void {
    this.participants.set(id, this.createParticipant({ id, name, connections: 0 }));
    this.changed();
  }

  // Лише якщо учасника не вдалося записати в базу.
  remove(id: string): void {
    this.participants.delete(id);
    this.changed();
  }

  connected(id: string): void {
    this.participants.get(id)!.connections++;
    this.changed(id);
  }

  disconnected(id: string): void {
    this.participants.get(id)!.connections--;
    this.changed(id);
  }
}
