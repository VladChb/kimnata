import { z } from "zod";

// Дошка має сталий розмір у власних одиницях, як 16:9 на проєкторі. Кожен екран
// масштабує її під себе, тому лінія лягає в те саме місце на телефоні й на ПК.
export const BOARD_WIDTH = 1600;
export const BOARD_HEIGHT = 900;

// Кольори й товщини передаємо номером: так сервер легко перевірить, що їх 6 і 3.
export const BOARD_COLORS = ["#2B1D45", "#E5484D", "#F08A24", "#2E9E5B", "#3B82F6", "#8B5CF6"] as const;
export const BOARD_SIZES = [4, 10, 24] as const;

// Межі, щоб один учасник не завалив кімнату.
export const MAX_POINTS_PER_PART = 50;
export const MAX_POINTS_PER_STROKE = 2000;
export const MAX_BOARD_POINTS = 50_000;
export const MAX_BOARD_ITEMS = 1000;
export const MAX_BOARD_EVENTS_PER_SECOND = 40;
export const MAX_NOTE_LENGTH = 100;

// Точка [x, y] у цілих одиницях дошки.
const pointSchema = z.tuple([z.int().min(0).max(BOARD_WIDTH), z.int().min(0).max(BOARD_HEIGHT)]);
export type Point = z.infer<typeof pointSchema>;

const pointsSchema = z.array(pointSchema).min(1).max(MAX_POINTS_PER_PART);
const colorSchema = z
  .int()
  .min(0)
  .max(BOARD_COLORS.length - 1);

// Лінія приходить частинами, доки людина малює. Першу частину надсилає start.
export const strokeStartSchema = z.strictObject({
  color: colorSchema,
  size: z
    .int()
    .min(0)
    .max(BOARD_SIZES.length - 1),
  points: pointsSchema,
});
export const strokePointsSchema = z.strictObject({ points: pointsSchema });

export const noteSchema = z.strictObject({
  color: colorSchema,
  point: pointSchema,
  // \p{Cc} — керівні символи, наприклад переведення рядка.
  text: z
    .string()
    .trim()
    .min(1)
    .max(MAX_NOTE_LENGTH)
    .refine((text) => !/\p{Cc}/u.test(text)),
});

// Події без даних: кінець лінії, скасування, очищення.
export const emptySchema = z.strictObject({});

export type StrokeInput = z.infer<typeof strokeStartSchema>;
export type NoteInput = z.infer<typeof noteSchema>;

// Автора не надсилаємо: учасникам не треба знати, хто що намалював.
export type BoardItem =
  | ({ kind: "stroke"; id: number } & StrokeInput)
  | ({ kind: "note"; id: number } & NoteInput);

// Подія board:change. Увесь малюнок (board:snapshot) приходить лише після підключення.
export type BoardChange =
  | { type: "add"; item: BoardItem }
  | { type: "points"; id: number; points: Point[] }
  | { type: "remove"; id: number }
  | { type: "clear" };

export interface BoardSnapshot {
  items: BoardItem[];
}

// Застосовує зміну до списку елементів. Спільна для сторінки учасника й тестів.
export function applyBoardChange(items: BoardItem[], change: BoardChange): void {
  switch (change.type) {
    case "add":
      items.push(change.item);
      break;
    case "points": {
      const item = items.find(({ id }) => id === change.id);
      if (item?.kind === "stroke") item.points.push(...change.points);
      break;
    }
    case "remove": {
      const index = items.findIndex(({ id }) => id === change.id);
      if (index >= 0) items.splice(index, 1);
      break;
    }
    case "clear":
      items.length = 0;
      break;
  }
}
