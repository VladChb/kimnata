import { BOARD_COLORS, BOARD_HEIGHT, BOARD_SIZES, BOARD_WIDTH, type BoardItem, type Point } from "@kimnata/shared/board";

// Колір паперу. Такий самий має застосунок і збережений PNG.
export const PAPER = "#FFF8EE";

export interface Line {
  color: number;
  size: number;
  points: Point[];
}

// Малює всі лінії в одиницях дошки. Нотатки показує сторінка поверх полотна:
// так текст учасника завжди лишається текстом, а не HTML.
export function drawBoard(context: CanvasRenderingContext2D, items: BoardItem[], current: Line | null): void {
  const scale = context.canvas.width / BOARD_WIDTH;
  context.setTransform(scale, 0, 0, scale, 0, 0);
  context.fillStyle = PAPER;
  context.fillRect(0, 0, BOARD_WIDTH, BOARD_HEIGHT);
  context.lineCap = "round";
  context.lineJoin = "round";
  for (const item of items) {
    if (item.kind === "stroke") drawLine(context, item);
  }
  if (current) drawLine(context, current);
}

function drawLine(context: CanvasRenderingContext2D, { color, size, points }: Line): void {
  const [first, ...rest] = points;
  if (!first) return;
  context.strokeStyle = BOARD_COLORS[color] ?? BOARD_COLORS[0];
  context.lineWidth = BOARD_SIZES[size] ?? BOARD_SIZES[0];
  context.beginPath();
  context.moveTo(first[0], first[1]);
  // Лінію нульової довжини не видно, тому одна точка стає крапкою.
  if (rest.length === 0) context.lineTo(first[0] + 0.01, first[1]);
  for (const [x, y] of rest) context.lineTo(x, y);
  context.stroke();
}
