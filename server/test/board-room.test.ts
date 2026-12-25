import assert from "node:assert/strict";
import { beforeEach, describe, test } from "node:test";
import {
  applyBoardChange,
  MAX_BOARD_ITEMS,
  MAX_POINTS_PER_PART,
  MAX_POINTS_PER_STROKE,
  type BoardChange,
  type BoardItem,
  type Point,
} from "@kimnata/shared/board";
import { BoardRoom } from "../src/board-room.ts";
import { EventLimit, HOST_AUTHOR, type DrawingBoard } from "../src/drawing-board.ts";

const ok = { ok: true };
const error = (code: string) => ({ ok: false, error: code });
const line = (color: number, ...points: Point[]) => ({ color, size: 1, points });
const note = (text: string) => ({ color: 2, point: [100, 100] as Point, text });

describe("правила дошки", () => {
  let room: BoardRoom;
  let board: DrawingBoard;
  let changes: BoardChange[];

  beforeEach(() => {
    changes = [];
    room = new BoardRoom({ id: "r", code: "123456", userId: "u" }, () => {}, (change) => changes.push(change));
    room.add("olia", "Оля");
    room.add("ivan", "Іван");
    board = room.board;
  });

  // Те, що бачить учасник, який був на зв'язку від початку.
  const seen = () => {
    const items: BoardItem[] = [];
    for (const change of structuredClone(changes)) applyBoardChange(items, change);
    return items;
  };

  test("троє малюють одночасно, а частини ліній не змішуються", () => {
    assert.deepEqual(board.startStroke("olia", "olia-tab", line(0, [0, 0])), ok);
    assert.deepEqual(board.startStroke("ivan", "ivan-tab", line(1, [500, 500])), ok);
    assert.deepEqual(board.startStroke(HOST_AUTHOR, "host-phone", line(2, [900, 100])), ok);
    board.addPoints("ivan-tab", [[510, 510]]);
    board.addPoints("olia-tab", [[10, 10]]);
    board.endStroke("olia-tab");
    board.addPoints("ivan-tab", [[520, 520]]);

    const strokes = board.items().map((item) => (item.kind === "stroke" ? [item.color, item.points] : null));
    assert.deepEqual(strokes, [
      [0, [[0, 0], [10, 10]]],
      [1, [[500, 500], [510, 510], [520, 520]]],
      [2, [[900, 100]]],
    ]);
    // Після закінчення лінії точки до неї більше не додаються.
    assert.deepEqual(board.addPoints("olia-tab", [[20, 20]]), error("wrong_phase"));
    // Новий учасник отримує те саме, що бачили всі від початку.
    assert.deepEqual(board.items(), seen());
  });

  test("скасування прибирає лише власну останню дію", () => {
    board.startStroke("olia", "olia-tab", line(0, [0, 0]));
    board.endStroke("olia-tab");
    board.addNote("olia", note("Привіт"));
    board.startStroke("ivan", "ivan-tab", line(1, [5, 5]));
    board.endStroke("ivan-tab");

    assert.deepEqual(board.undo("olia"), ok);
    assert.deepEqual(
      board.items().map(({ kind }) => kind),
      ["stroke", "stroke"],
    );
    assert.deepEqual(board.undo("olia"), ok);
    // Лінія Івана лишилася, хоч вона й остання на дошці.
    assert.deepEqual(board.items(), [{ kind: "stroke", id: 3, ...line(1, [5, 5]) }]);
    assert.deepEqual(board.undo("olia"), error("nothing_to_undo"));
    assert.deepEqual(board.items(), seen());
  });

  test("лінію, яку скасували посеред малювання, далі не продовжити", () => {
    board.startStroke("olia", "olia-tab", line(0, [0, 0]));
    board.undo("olia");
    assert.deepEqual(board.addPoints("olia-tab", [[1, 1]]), error("wrong_phase"));
    assert.deepEqual(board.items(), []);
  });

  test("очищення прибирає все й зупиняє лінії, які ще малюють", () => {
    board.startStroke("olia", "olia-tab", line(0, [0, 0]));
    board.addNote("ivan", note("Ідея"));
    assert.deepEqual(board.clear(), ok);
    assert.deepEqual(board.items(), []);
    assert.deepEqual(changes.at(-1), { type: "clear" });
    assert.deepEqual(board.addPoints("olia-tab", [[1, 1]]), error("wrong_phase"));
    assert.deepEqual(board.undo("ivan"), error("nothing_to_undo"));
  });

  test("автора ліній не бачить ніхто", () => {
    board.startStroke("olia", "olia-tab", line(0, [0, 0]));
    board.addNote("olia", note("Привіт"));
    const sent = JSON.stringify([changes, board.items(), room.hostState(), room.screenState(), room.guestState("ivan")]);
    assert.doesNotMatch(sent, /olia|author/);
  });

  test("задовга лінія й переповнена дошка не приймаються", () => {
    const part = Array.from({ length: MAX_POINTS_PER_PART }, (_, index): Point => [index, index]);
    board.startStroke("olia", "olia-tab", line(0, ...part));
    for (let sent = MAX_POINTS_PER_PART; sent < MAX_POINTS_PER_STROKE; sent += MAX_POINTS_PER_PART) {
      assert.deepEqual(board.addPoints("olia-tab", part), ok);
    }
    assert.deepEqual(board.addPoints("olia-tab", [[1, 1]]), error("board_full"));

    for (let count = 1; count < MAX_BOARD_ITEMS; count++) board.addNote("ivan", note(`№${count}`));
    assert.deepEqual(board.addNote("ivan", note("Ще одна")), error("board_full"));
    assert.deepEqual(board.startStroke("ivan", "ivan-tab", line(0, [0, 0])), error("board_full"));
    // Після очищення місце знову є.
    board.clear();
    assert.deepEqual(board.addNote("ivan", note("Ще одна")), ok);
  });

  test("команди вікторини на дошці не діють", () => {
    for (const command of ["next", "pause", "resume", "extend", "reveal"] as const) {
      assert.deepEqual(room.control(command), error("wrong_phase"));
    }
  });
});

describe("межа подій за секунду", () => {
  test("зайві події відкидаються, а за секунду лічильник починається знову", () => {
    let now = 0;
    const limit = new EventLimit(3, () => now);
    assert.deepEqual([limit.take(), limit.take(), limit.take(), limit.take()], [true, true, true, false]);
    now = 999;
    assert.equal(limit.take(), false);
    now = 1000;
    assert.equal(limit.take(), true);
  });
});
