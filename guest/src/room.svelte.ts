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

  async answer(questionIndex: number, option: number): Promise<void> {
    this.error = "";
    // Без зв'язку пакет надіслав би відповідь пізніше, коли питання вже інше.
    if (!this.#socket?.connected) {
      this.error = "Немає зв'язку, зачекайте";
      return;
    }
    try {
      const reply: SessionReply = await this.#socket
        .timeout(5000)
        .emitWithAck("quiz:answer", { questionIndex, option });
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
