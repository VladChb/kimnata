import {
  applyBoardChange,
  type BoardChange,
  type BoardItem,
  type BoardSnapshot,
  type NoteInput,
  type Point,
  type StrokeInput,
} from "@kimnata/shared/board";
import type { GuestState, SessionReply } from "@kimnata/shared/sessions";
import { io, type Socket } from "socket.io-client";
import { forgetKey, saveKey, type SavedKey } from "./saved-key.ts";

type Status =
  | "outside" // ще не ввійшли
  | "connecting"
  | "online"
  | "offline" // зв'язок зник, пробуємо знову
  | "closed"; // кімнати вже немає

const errorTexts: Record<string, string> = {
  session_not_found: "Кімнати з таким кодом немає",
  session_full: "У кімнаті вже немає місць",
  name_taken: "Це ім'я вже зайняте, виберіть інше",
  too_many_attempts: "Забагато спроб, зачекайте хвилину",
  invalid_data: "Перевірте код та ім'я",
  question_closed: "Час на це питання вже вийшов",
  question_paused: "Ведучий поставив гру на паузу",
  already_answered: "Відповідь уже прийнято",
  poll_closed: "Голосування вже завершено",
  board_full: "Дошка заповнена, попросіть ведучого її очистити",
  nothing_to_undo: "Скасовувати вже нічого",
  too_many_events: "Забагато дій за раз, малюйте трохи повільніше",
  wrong_guess: "Не вгадали, спробуйте ще",
  words_closed: "Збір слів уже завершено",
  word_removed: "Ведучий прибрав це слово, напишіть інше",
  too_many_words: "Ви вже надіслали всі свої слова",
  forbidden: "Зараз малює інший учасник",
};

const errorText = (code: unknown) =>
  (typeof code === "string" && errorTexts[code]) || "Помилка сервера, спробуйте ще раз";

// Зв'язок із кімнатою. $state у Svelte робить те саме, що INotifyPropertyChanged
// у C#: сторінка сама перемальовує місця, де це значення використано.
export class Room {
  status = $state<Status>("outside");
  // $state.raw: сервер щоразу надсилає стан цілком, стежити за кожним полем не треба.
  data = $state.raw<GuestState | null>(null);
  // Коли надійшов стан, за годинником сторінки.
  receivedAt = $state(0);
  error = $state("");
  // Малюнок дошки змінюється дуже часто, тому це звичайний масив, а не $state.
  // Сторінці про зміну повідомляє лічильник boardVersion.
  boardItems: BoardItem[] = [];
  boardVersion = $state(0);
  #socket: Socket | undefined;

  // Просить ключ учасника й підключається.
  async join(code: string, name: string): Promise<void> {
    this.error = "";
    try {
      const reply = await fetch("/sessions/join", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ code, name }),
      });
      const data = (await reply.json()) as { participantKey?: string; error?: string };
      if (!data.participantKey) {
        this.error = errorText(data.error);
        return;
      }
      this.connect({ code, name, key: data.participantKey });
    } catch {
      this.error = "Немає зв'язку із сервером";
    }
  }

  connect(saved: SavedKey): void {
    this.#socket?.disconnect();
    this.status = "connecting";
    this.error = "";
    // /guest — окремий канал для учасників.
    const socket = io("/guest", { transports: ["websocket"], auth: { participantKey: saved.key } });
    this.#socket = socket;

    socket.on("connect", () => {
      this.status = "online";
      saveKey(saved);
    });
    socket.on("session:state", (state: GuestState) => {
      this.data = state;
      this.receivedAt = performance.now();
      this.error = "";
    });
    socket.on("board:snapshot", ({ items }: BoardSnapshot) => {
      this.boardItems = items;
      this.boardVersion++;
    });
    socket.on("board:change", (change: BoardChange) => {
      applyBoardChange(this.boardItems, change);
      this.boardVersion++;
    });
    socket.on("session:closed", () => this.#close(saved));
    socket.on("disconnect", () => {
      if (this.status !== "closed") this.status = "offline";
    });
    socket.on("connect_error", (error) => {
      // Ключ не діє: кімнату закрили або сервер перезапустили.
      if (error.message === "unauthorized") this.#close(saved);
      else if (this.status !== "closed") this.status = "offline";
    });
  }

  // Відповідь у вікторині.
  answer(questionIndex: number, option: number): Promise<void> {
    return this.#send("quiz:answer", { questionIndex, option });
  }

  vote(pollIndex: number, option: number): Promise<void> {
    return this.#send("poll:vote", { pollIndex, option });
  }

  // Здогадка в «Вгадай малюнок». Чи правильна, вирішує сервер.
  guess(roundIndex: number, text: string): Promise<void> {
    return this.#send("drawing:guess", { roundIndex, text });
  }

  sendWord(text: string): Promise<void> {
    return this.#send("words:send", { text });
  }

  // Лінію надсилаємо, не чекаючи відповіді: Socket.IO зберігає порядок подій.
  startStroke(stroke: StrokeInput): void {
    this.#emitBoard("board:stroke_start", stroke);
  }

  addPoints(points: Point[]): void {
    this.#emitBoard("board:stroke_points", { points });
  }

  endStroke(): void {
    this.#emitBoard("board:stroke_end", {});
  }

  note(note: NoteInput): Promise<void> {
    return this.#send("board:note", note);
  }

  undo(): Promise<void> {
    return this.#send("board:undo", {});
  }

  #emitBoard(event: string, data: object): void {
    // Без зв'язку частини лінії загубляться, а після підключення прийде весь малюнок.
    if (!this.#socket?.connected) return;
    this.#socket.emit(event, data, (reply: SessionReply) => {
      // wrong_phase: лінію вже скасували чи очистили, нічого показувати не треба.
      if (!reply.ok && reply.error !== "wrong_phase") this.error = errorText(reply.error);
    });
  }

  async #send(event: string, data: object): Promise<void> {
    this.error = "";
    // Без зв'язку пакет надіслав би відповідь пізніше, коли питання вже інше.
    if (!this.#socket?.connected) {
      this.error = "Немає зв'язку, зачекайте";
      return;
    }
    try {
      const reply: SessionReply = await this.#socket.timeout(5000).emitWithAck(event, data);
      if (!reply.ok) this.error = errorText(reply.error);
    } catch {
      this.error = "Немає відповіді від сервера, спробуйте ще раз";
    }
  }

  leave(): void {
    this.status = "outside";
    this.data = null;
  }

  #close(saved: SavedKey): void {
    this.status = "closed";
    forgetKey(saved.key);
    this.#socket?.disconnect();
  }
}
