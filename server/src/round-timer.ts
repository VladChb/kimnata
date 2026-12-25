import type { TimerState } from "@kimnata/shared/sessions";

// Час раунду з паузою та подовженням. Рахуємо частинами, бо пауза зупиняє час.
// performance.now() не змінюється, якщо на сервері переведуть годинник.
export class RoundTimer {
  readonly #ended: () => void;
  readonly #now: () => number;
  #timeout: NodeJS.Timeout | undefined;
  #limitMs = 0;
  #elapsedMs = 0;
  // Коли таймер пішов востаннє. null під час паузи або коли він зупинений.
  #runningSince: number | null = null;

  constructor(ended: () => void, now = () => performance.now()) {
    this.#ended = ended;
    this.#now = now;
  }

  get isRunning(): boolean {
    return this.#runningSince !== null;
  }

  get limitMs(): number {
    return this.#limitMs;
  }

  elapsed(): number {
    return this.#elapsedMs + (this.#runningSince === null ? 0 : this.#now() - this.#runningSince);
  }

  start(limitMs: number): void {
    this.#elapsedMs = 0;
    this.#limitMs = limitMs;
    this.resume();
  }

  pause(): void {
    clearTimeout(this.#timeout);
    this.#elapsedMs = this.elapsed();
    this.#runningSince = null;
  }

  resume(): void {
    this.pause();
    this.#runningSince = this.#now();
    this.#timeout = setTimeout(this.#ended, Math.max(0, this.#limitMs - this.#elapsedMs));
  }

  extend(extraMs: number): void {
    this.#limitMs += extraMs;
    if (this.isRunning) this.resume();
  }

  // Скільки лишилося, а не час завершення: годинники пристроїв різні.
  state(): TimerState {
    return {
      remainingMs: Math.max(0, Math.round(this.#limitMs - this.elapsed())),
      paused: this.#runningSince === null,
    };
  }
}
