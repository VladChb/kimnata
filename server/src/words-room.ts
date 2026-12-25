import type {
  CloudWord,
  ControlCommand,
  GuestWordsState,
  HostWordsState,
  ScreenWordsState,
  SessionReply,
} from "@kimnata/shared/sessions";
import { Room, type Participant, type RoomChanged, type RoomInfo } from "./room.ts";

export interface WordsInfo extends RoomInfo {
  // Про що питає ведучий.
  topic: string;
}

export const MAX_WORDS_EACH = 5;
// На великому екрані більше слів усе одно не прочитати.
const SCREEN_WORDS = 60;

// «Київ», «київ» і « КИЇВ » — одне слово.
const keyOf = (text: string) => text.replace(/\s+/g, " ").trim().toLowerCase();

interface Word {
  // Так, як його написали вперше.
  text: string;
  authors: Set<string>;
}

// Хмара слів: що більше учасників надіслали слово, то воно більше на екрані.
export class WordsRoom extends Room {
  readonly info: WordsInfo;
  readonly #finished: (words: CloudWord[]) => void;
  // Ключ: слово малими літерами.
  readonly #words = new Map<string, Word>();
  // Слова, які прибрав ведучий. Надіслати їх знову не можна.
  readonly #removed = new Set<string>();
  #isOpen = true;

  constructor(info: WordsInfo, changed: RoomChanged, finished: (words: CloudWord[]) => void) {
    super(changed);
    this.info = info;
    this.#finished = finished;
  }

  get title(): string {
    return `Хмара слів: ${this.info.topic}`;
  }

  get isFinished(): boolean {
    return !this.#isOpen;
  }

  protected createParticipant(base: Participant): Participant {
    return base;
  }

  send(participantId: string, text: string): SessionReply {
    if (!this.#isOpen) return { ok: false, error: "words_closed" };
    const key = keyOf(text);
    if (this.#removed.has(key)) return { ok: false, error: "word_removed" };
    const word = this.#words.get(key) ?? { text: text.replace(/\s+/g, " ").trim(), authors: new Set() };
    if (word.authors.has(participantId)) return { ok: false, error: "already_answered" };
    if (this.#wordsOf(participantId).length >= MAX_WORDS_EACH) return { ok: false, error: "too_many_words" };
    word.authors.add(participantId);
    this.#words.set(key, word);
    this.changed(participantId);
    return { ok: true };
  }

  // Ведучий прибирає слово назавжди, навіть після завершення.
  removeWord(text: string): SessionReply {
    const key = keyOf(text);
    if (!this.#words.delete(key)) return { ok: false, error: "word_not_found" };
    this.#removed.add(key);
    this.changed();
    // Слова вже в базі, тому записуємо список наново.
    if (!this.#isOpen) this.#finished(this.#sorted());
    return { ok: true };
  }

  control(command: Exclude<ControlCommand, "close">): SessionReply {
    // Черги питань і таймера тут немає, тому діє лише завершення.
    if (command !== "reveal" || !this.#isOpen) return { ok: false, error: "wrong_phase" };
    this.#isOpen = false;
    this.changed();
    this.#finished(this.#sorted());
    return { ok: true };
  }

  stop(): void {}

  hostState(): HostWordsState {
    const { id, code, topic } = this.info;
    return {
      activity: "words",
      id,
      code,
      topic,
      isOpen: this.#isOpen,
      participants: [...this.participants.values()].map((participant) => ({
        name: participant.name,
        online: participant.connections > 0,
        hasAnswered: this.#wordsOf(participant.id).length > 0,
      })),
      words: this.#sorted(),
    };
  }

  guestState(participantId: string): GuestWordsState {
    return {
      activity: "words",
      name: this.participants.get(participantId)!.name,
      participantCount: this.participants.size,
      topic: this.info.topic,
      isOpen: this.#isOpen,
      myWords: this.#wordsOf(participantId),
      maxWords: MAX_WORDS_EACH,
    };
  }

  screenState(): ScreenWordsState {
    return {
      activity: "words",
      code: this.info.code,
      topic: this.info.topic,
      isOpen: this.#isOpen,
      people: [...this.participants.values()].map((participant) => ({
        name: participant.name,
        hasAnswered: this.#wordsOf(participant.id).length > 0,
      })),
      words: this.#sorted().slice(0, SCREEN_WORDS),
    };
  }

  #wordsOf(participantId: string): string[] {
    return [...this.#words.values()].filter(({ authors }) => authors.has(participantId)).map(({ text }) => text);
  }

  // Найчастіші перші. Хто надіслав слово, не показуємо.
  #sorted(): CloudWord[] {
    return [...this.#words.values()]
      .map(({ text, authors }) => ({ text, count: authors.size }))
      .sort((a, b) => b.count - a.count);
  }
}
