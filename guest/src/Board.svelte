<script lang="ts">
  import {
    BOARD_COLORS,
    BOARD_HEIGHT,
    BOARD_WIDTH,
    MAX_NOTE_LENGTH,
    MAX_POINTS_PER_PART,
    MAX_POINTS_PER_STROKE,
    type BoardItem,
    type Point,
  } from "@kimnata/shared/board";
  import { drawBoard, type Line } from "./board-drawing.ts";
  import type { Room } from "./room.svelte.ts";

  interface Props {
    room: Room;
    // У «Вгадай малюнок» малює лише той, чия черга, а нотаток немає.
    canDraw?: boolean;
    allowsNotes?: boolean;
  }

  let { room, canDraw = true, allowsNotes = true }: Props = $props();

  const colorNames = ["Темний", "Червоний", "Помаранчевий", "Зелений", "Синій", "Фіолетовий"];
  const sizeNames = ["Тонка", "Середня", "Товста"];

  let color = $state(0);
  let size = $state(1);
  let noteText = $state("");
  // Наступне натискання на дошку поставить нотатку, а не почне лінію.
  let isPlacingNote = $state(false);
  let canvas: HTMLCanvasElement;

  // Лінія, яку зараз малює ця людина. Її видно одразу, ще до відповіді сервера.
  let current: Line | null = null;
  // Точки, які ще не надіслано. Надсилаємо частинами, а не кожну окремо.
  let unsent: Point[] = [];
  let flushTimer: ReturnType<typeof setTimeout> | undefined;

  const notes = $derived.by(() => {
    // Читаємо лічильник, щоб Svelte знав: після зміни дошки треба перерахувати.
    void room.boardVersion;
    return room.boardItems.filter((item): item is Extract<BoardItem, { kind: "note" }> => item.kind === "note");
  });

  function redraw(): void {
    const context = canvas?.getContext("2d");
    if (context) drawBoard(context, room.boardItems, current);
  }

  // Після кожної зміни дошки малюємо її заново.
  $effect(() => {
    void room.boardVersion;
    redraw();
  });

  // Полотно має стільки пікселів, скільки екран, інакше лінії розмиті.
  $effect(() => {
    const observer = new ResizeObserver(() => {
      const rect = canvas.getBoundingClientRect();
      canvas.width = Math.round(rect.width * devicePixelRatio);
      canvas.height = Math.round(rect.height * devicePixelRatio);
      redraw();
    });
    observer.observe(canvas);
    return () => observer.disconnect();
  });

  // Черга малювати закінчилася посеред лінії: завершуємо її.
  $effect(() => {
    if (!canDraw) {
      isPlacingNote = false;
      finish();
    }
  });

  const clamp = (value: number, max: number) => Math.min(Math.max(Math.round(value), 0), max);

  // Переводить місце на екрані в одиниці дошки.
  function toBoard(event: PointerEvent): Point {
    const rect = canvas.getBoundingClientRect();
    return [
      clamp(((event.clientX - rect.left) / rect.width) * BOARD_WIDTH, BOARD_WIDTH),
      clamp(((event.clientY - rect.top) / rect.height) * BOARD_HEIGHT, BOARD_HEIGHT),
    ];
  }

  function begin(point: Point): void {
    current = { color, size, points: [point] };
    room.startStroke({ color, size, points: [point] });
  }

  function flush(): void {
    clearTimeout(flushTimer);
    flushTimer = undefined;
    if (unsent.length === 0) return;
    room.addPoints(unsent);
    unsent = [];
  }

  function finish(): void {
    if (!current) return;
    flush();
    room.endStroke();
    current = null;
    redraw();
  }

  function down(event: PointerEvent): void {
    if (!canDraw) return;
    if (isPlacingNote) return void placeNote(toBoard(event));
    // Палець, що вийшов за край дошки, усе одно закінчує лінію тут.
    canvas.setPointerCapture(event.pointerId);
    begin(toBoard(event));
    redraw();
  }

  function move(event: PointerEvent): void {
    if (!current) return;
    // Браузер може зібрати кілька рухів в одну подію. Беремо всі, щоб лінія була плавною.
    for (const part of event.getCoalescedEvents?.() ?? [event]) {
      const point = toBoard(part);
      const last = current.points.at(-1)!;
      // Майже та сама точка нічого не додає до малюнка.
      if (Math.abs(point[0] - last[0]) + Math.abs(point[1] - last[1]) < 3) continue;
      if (current.points.length >= MAX_POINTS_PER_STROKE) {
        // Дуже довгу лінію продовжуємо новою, бо сервер обмежує довжину.
        finish();
        begin(last);
      }
      current!.points.push(point);
      unsent.push(point);
      if (unsent.length >= MAX_POINTS_PER_PART) flush();
    }
    // Частина йде щонайменше раз на 50 мс, щоб інші бачили лінію під час малювання.
    flushTimer ??= setTimeout(flush, 50);
    redraw();
  }

  async function placeNote(point: Point): Promise<void> {
    const text = noteText.trim();
    if (!text) return;
    isPlacingNote = false;
    noteText = "";
    await room.note({ color, point, text });
  }

  const percent = (value: number, total: number) => `${(value / total) * 100}%`;
</script>

<main class="board-page">
  {#if canDraw}
  <div class="tools" role="toolbar" aria-label="Інструменти дошки">
    {#each BOARD_COLORS as value, index (value)}
      <button
        class="swatch"
        style:background={value}
        aria-label={colorNames[index]}
        aria-pressed={color === index}
        onclick={() => (color = index)}
      ></button>
    {/each}
    {#each sizeNames as name, index (name)}
      <button class="size" aria-label={name} aria-pressed={size === index} onclick={() => (size = index)}>
        <span style:width="{6 + index * 6}px" style:height="{6 + index * 6}px"></span>
      </button>
    {/each}
    {#if allowsNotes}
      <button class="text" aria-pressed={isPlacingNote} onclick={() => (isPlacingNote = !isPlacingNote)}>Нотатка</button>
    {/if}
    <button class="text" onclick={() => room.undo()}>Скасувати</button>
  </div>
  {/if}

  {#if isPlacingNote}
    <form class="note-form" onsubmit={(event) => event.preventDefault()}>
      <input bind:value={noteText} maxlength={MAX_NOTE_LENGTH} placeholder="Текст нотатки" aria-label="Текст нотатки" />
      <p>{noteText.trim() ? "Натисніть на дошку, щоб поставити нотатку." : "Напишіть текст нотатки."}</p>
    </form>
  {/if}

  <div class="board">
    <canvas
      bind:this={canvas}
      class:placing={isPlacingNote}
      class:readonly={!canDraw}
      aria-label={canDraw ? "Дошка для малювання" : "Малюнок"}
      onpointerdown={down}
      onpointermove={move}
      onpointerup={finish}
      onpointercancel={finish}
    ></canvas>
    {#each notes as note (note.id)}
      <!-- Текст учасника вставляємо як текст: HTML у ньому не спрацює. -->
      <div
        class="note"
        style:left={percent(note.point[0], BOARD_WIDTH)}
        style:top={percent(note.point[1], BOARD_HEIGHT)}
        style:color={BOARD_COLORS[note.color]}
      >
        {note.text}
      </div>
    {/each}
  </div>

  <!-- Хто лише дивиться на гру, бачить помилки над дошкою, у Drawing.svelte. -->
  {#if room.error && canDraw}<p role="alert">{room.error}</p>{/if}
  <p class="hint">Поверніть телефон, щоб дошка була більшою.</p>
</main>

<style>
  /* Дошці потрібна вся ширина екрана, а не вузька колонка, як питанням. */
  :global(#app:has(.board-page)) {
    max-width: none;
    padding: 0.5rem;
  }

  main {
    display: grid;
    gap: 0.5rem;
  }

  .tools {
    display: flex;
    flex-wrap: wrap;
    gap: 0.375rem;
    justify-content: center;
  }

  .tools button {
    width: 2.75rem;
    min-height: 2.75rem;
    padding: 0;
    border-radius: 50%;
  }

  .tools .text {
    width: auto;
    border-radius: 1.375rem;
    padding: 0 1rem;
  }

  .tools [aria-pressed="true"] {
    outline: 3px solid white;
    outline-offset: 2px;
  }

  /* Обвідка, щоб темний колір було видно на темному тлі. */
  .swatch {
    box-shadow: inset 0 0 0 2px var(--lilac);
  }

  .size {
    display: grid;
    place-items: center;
    background: var(--lilac);
  }

  .size span {
    border-radius: 50%;
    background: var(--ink);
  }

  .note-form {
    display: grid;
    gap: 0.375rem;
    text-align: center;
  }

  /* Дошка 16:9, але не вища за екран: на телефоні боком видно її всю.
     --board-reserved: скільки висоти займає все інше на сторінці. */
  .board {
    position: relative;
    width: min(100%, calc((100dvh - var(--board-reserved, 8rem)) * 16 / 9));
    aspect-ratio: 16 / 9;
    margin: 0 auto;
    container-type: inline-size;
  }

  canvas {
    display: block;
    width: 100%;
    height: 100%;
    border-radius: 0.5rem;
    /* Інакше палець прокручував би сторінку замість малювання. */
    touch-action: none;
  }

  canvas.placing {
    cursor: copy;
  }

  /* Хто лише дивиться, може прокручувати сторінку пальцем по малюнку. */
  canvas.readonly {
    touch-action: auto;
  }

  /* Розміри в cqw — частках ширини дошки, як і в застосунку: 28 з 1600 одиниць. */
  .note {
    position: absolute;
    max-width: 20cqw;
    padding: 0.5cqw 0.75cqw;
    border-radius: 0.5cqw;
    background: #ffe9a8;
    font-size: 1.75cqw;
    line-height: 1.25;
    overflow-wrap: anywhere;
    pointer-events: none;
  }

  .hint {
    text-align: center;
    color: var(--lilac);
  }

  @media (orientation: landscape) {
    .hint {
      display: none;
    }
  }
</style>
