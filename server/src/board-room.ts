import type { BoardChange } from "@kimnata/shared/board";
import type {
  ControlCommand,
  GuestBoardState,
  HostBoardState,
  ScreenBoardState,
  SessionReply,
} from "@kimnata/shared/sessions";
import { DrawingBoard, type BoardOwner } from "./drawing-board.ts";
import { Room, type Participant, type RoomChanged, type RoomInfo } from "./room.ts";

// Спільна дошка: малюють усі, зокрема ведучий, і всі можуть ставити нотатки.
export class BoardRoom extends Room implements BoardOwner {
  readonly info: RoomInfo;
  readonly board: DrawingBoard;
  readonly allowsNotes = true;

  constructor(info: RoomInfo, changed: RoomChanged, drew: (change: BoardChange) => void) {
    super(changed);
    this.info = info;
    this.board = new DrawingBoard(drew);
  }

  get title(): string {
    return "Спільна дошка";
  }

  get isFinished(): boolean {
    return false;
  }

  canDraw(_author: string): boolean {
    return true;
  }

  protected createParticipant(base: Participant): Participant {
    return base;
  }

  // Команд вікторини на дошці немає.
  control(_command: Exclude<ControlCommand, "close">): SessionReply {
    return { ok: false, error: "wrong_phase" };
  }

  stop(): void {}

  hostState(): HostBoardState {
    const { id, code } = this.info;
    return {
      activity: "board",
      id,
      code,
      participants: [...this.participants.values()].map(({ name, connections }) => ({
        name,
        online: connections > 0,
      })),
    };
  }

  guestState(participantId: string): GuestBoardState {
    return {
      activity: "board",
      name: this.participants.get(participantId)!.name,
      participantCount: this.participants.size,
    };
  }

  screenState(): ScreenBoardState {
    return {
      activity: "board",
      code: this.info.code,
      people: [...this.participants.values()].map(({ name }) => ({ name, hasAnswered: false })),
    };
  }
}
