import {
  MAX_BOARD_ITEMS,
  MAX_BOARD_POINTS,
  MAX_POINTS_PER_STROKE,
  type BoardChange,
  type BoardItem,
  type NoteInput,
  type Point,
  type StrokeInput,
} from "@kimnata/shared/board";
import type { SessionReply } from "@kimnata/shared/sessions";

// Автор елементів, які малює ведучий. Номери учасників — UUID, тому не збіжуться.
export const HOST_AUTHOR = "host";

// Елемент дошки разом з автором. Автора знає лише сервер.
type StoredItem = BoardItem & { author: string };
type StoredStroke = Extract<StoredItem, { kind: "stroke" }>;

// Кімната, у якій є дошка: спільна дошка або «Вгадай малюнок».
// Хто й що може на ній робити, вирішує сама кімната.
export interface BoardOwner {
  readonly board: DrawingBoard;
  readonly allowsNotes: boolean;
  canDraw(author: string): boolean;
}

// Малюнок: усі малюють одночасно, порядок задає сервер,
// а скасувати можна лише власну останню дію. Живе лише в пам'яті.
export class DrawingBoard {
  // Надсилає зміну всім, хто бачить дошку.
  readonly #drew: (change: BoardChange) => void;
  // За порядком появи: пізніші лежать поверх ранніх.
  #items: StoredItem[] = [];
  // Лінії, які зараз малюють. Ключ: з'єднання, бо одна людина може мати дві вкладки.
  readonly #drawing = new Map<string, StoredStroke>();
  #nextId = 1;
  #pointCount = 0;

  constructor(drew: (change: BoardChange) => void) {
    this.#drew = drew;
  }

  // Увесь малюнок для того, хто щойно підключився. Без авторів.
  items(): BoardItem[] {
    return this.#items.map(({ author: _, ...item }) => item);
  }

  startStroke(author: string, connection: string, { color, size, points }: StrokeInput): SessionReply {
    if (!this.#hasRoom(points.length)) return { ok: false, error: "board_full" };
    const stroke: StoredStroke = { kind: "stroke", id: this.#nextId++, color, size, points: [...points], author };
    this.#items.push(stroke);
    this.#pointCount += points.length;
    this.#drawing.set(connection, stroke);
    this.#drew({ type: "add", item: this.#public(stroke) });
    return { ok: true };
  }

  addPoints(connection: string, points: Point[]): SessionReply {
    const stroke = this.#drawing.get(connection);
    // Лінії немає: її скасували, дошку очистили або частина запізнилася.
    if (!stroke) return { ok: false, error: "wrong_phase" };
    if (stroke.points.length + points.length > MAX_POINTS_PER_STROKE || !this.#hasRoom(points.length, 0)) {
      return { ok: false, error: "board_full" };
    }
    stroke.points.push(...points);
    this.#pointCount += points.length;
    this.#drew({ type: "points", id: stroke.id, points });
    return { ok: true };
  }

  // Також коли з'єднання зникло посеред лінії.
  endStroke(connection: string): SessionReply {
    this.#drawing.delete(connection);
    return { ok: true };
  }

  addNote(author: string, { color, point, text }: NoteInput): SessionReply {
    if (!this.#hasRoom(0)) return { ok: false, error: "board_full" };
    const note: StoredItem = { kind: "note", id: this.#nextId++, color, point, text, author };
    this.#items.push(note);
    this.#drew({ type: "add", item: this.#public(note) });
    return { ok: true };
  }

  // Прибирає останню дію саме цього автора, а не останню на дошці.
  undo(author: string): SessionReply {
    const index = this.#items.findLastIndex((item) => item.author === author);
    if (index < 0) return { ok: false, error: "nothing_to_undo" };
    const [item] = this.#items.splice(index, 1);
    if (item!.kind === "stroke") {
      this.#pointCount -= item!.points.length;
      // Якщо лінію ще малюють, наступні частини вже нікуди не підуть.
      for (const [connection, stroke] of this.#drawing) {
        if (stroke === item) this.#drawing.delete(connection);
      }
    }
    this.#drew({ type: "remove", id: item!.id });
    return { ok: true };
  }

  // Також зупиняє лінії, які ще малюють.
  clear(): SessionReply {
    this.#items = [];
    this.#drawing.clear();
    this.#pointCount = 0;
    this.#drew({ type: "clear" });
    return { ok: true };
  }

  // Чи вміститься ще newPoints точок і newItems елементів.
  #hasRoom(newPoints: number, newItems = 1): boolean {
    return this.#items.length + newItems <= MAX_BOARD_ITEMS && this.#pointCount + newPoints <= MAX_BOARD_POINTS;
  }

  #public({ author: _, ...item }: StoredItem): BoardItem {
    // Копія точок: інакше зміна збереженої лінії змінила б і вже надіслане.
    return item.kind === "stroke" ? { ...item, points: [...item.points] } : item;
  }
}

// Скільки подій приймаємо від одного з'єднання за секунду. Решту відкидаємо.
export class EventLimit {
  readonly #max: number;
  readonly #now: () => number;
  #windowStart = Number.NEGATIVE_INFINITY;
  #count = 0;

  constructor(max: number, now: () => number = Date.now) {
    this.#max = max;
    this.#now = now;
  }

  take(): boolean {
    const now = this.#now();
    if (now - this.#windowStart >= 1000) {
      this.#windowStart = now;
      this.#count = 0;
    }
    this.#count++;
    return this.#count <= this.#max;
  }
}
