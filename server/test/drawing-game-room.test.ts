import assert from "node:assert/strict";
import { setTimeout as sleep } from "node:timers/promises";
import { afterEach, beforeEach, describe, test } from "node:test";
import type { BoardChange } from "@kimnata/shared/board";
import { DrawingGameRoom, guessPoints, normalizeGuess, type SavedRound } from "../src/drawing-game-room.ts";
import { HOST_AUTHOR } from "../src/drawing-board.ts";

const ok = { ok: true };
const error = (code: string) => ({ ok: false, error: code });

describe("перевірка здогадки", () => {
  test("не важать регістр, пробіли, «е» та «є», апостроф", () => {
    assert.equal(normalizeGuess("  Кролик "), "кролик");
    assert.equal(normalizeGuess("М’ЯЧ"), normalizeGuess("м'яч"));
    assert.equal(normalizeGuess("мяч"), normalizeGuess("м'яч"));
    assert.equal(normalizeGuess("мити   посуд"), "мити посуд");
    assert.equal(normalizeGuess("пiнгвiн") === normalizeGuess("пінгвін"), false);
    assert.equal(normalizeGuess("ЄНОТ"), normalizeGuess("енот"));
  });

  test("швидша відповідь дає більше балів", () => {
    assert.equal(guessPoints(0, 80_000), 100);
    assert.equal(guessPoints(40_000, 80_000), 75);
    assert.equal(guessPoints(90_000, 80_000), 50);
  });
});

describe("правила «Вгадай малюнок»", () => {
  let now: number;
  let room: DrawingGameRoom;
  let rounds: SavedRound[];
  let changes: BoardChange[];

  const create = (laps = 1) => {
    room = new DrawingGameRoom(
      { id: "r", code: "123456", userId: "u", laps },
      { changed: () => {}, drew: (change) => changes.push(change), roundEnded: (round) => rounds.push(round) },
      () => now,
      30,
    );
    for (const [id, name] of [["olia", "Оля"], ["ivan", "Іван"], ["petro", "Петро"]] as const) {
      room.add(id, name);
      room.connected(id);
    }
  };
  // Слово бачить лише той, хто малює.
  const ids: Record<string, string> = { Оля: "olia", Іван: "ivan", Петро: "petro", Марта: "marta" };
  const drawer = () => ids[room.hostState().participants.find(({ isDrawer }) => isDrawer)!.name]!;
  const word = () => room.guestState(drawer()).round!.word!;
  const round = () => room.guestState(drawer()).round!.index;

  beforeEach(() => {
    now = 0;
    rounds = [];
    changes = [];
    create();
  });
  afterEach(() => room.stop());

  test("почати можна, коли учасників щонайменше двоє", () => {
    const single = new DrawingGameRoom(
      { id: "s", code: "654321", userId: "u", laps: 1 },
      { changed: () => {}, drew: () => {}, roundEnded: () => {} },
    );
    single.add("olia", "Оля");
    assert.deepEqual(single.control("next"), error("not_enough_players"));
    assert.deepEqual(room.control("next"), ok);
    assert.equal(room.phase, "drawing");
    assert.deepEqual(room.control("next"), error("wrong_phase"));
  });

  test("слово до кінця раунду бачить лише той, хто малює", () => {
    room.control("next");
    assert.equal(drawer(), "olia");
    const secret = word();
    const others = JSON.stringify([room.hostState(), room.screenState(), room.guestState("ivan"), room.guestState("petro")]);
    assert.equal(others.includes(secret), false);
    assert.equal(room.hostState().round!.word, null);

    room.control("reveal");
    assert.equal(room.screenState().round!.word, secret);
    assert.equal(room.guestState("ivan").round!.word, secret);
    // Після раунду Оля бачить, що малювала саме вона, але малювати вже не може.
    assert.equal(room.guestState("olia").round!.isDrawer, true);
    assert.equal(room.canDraw("olia"), false);
  });

  test("неправильна здогадка нічого не змінює, правильна дає бали обом", () => {
    room.control("next");
    now = 40_000;
    assert.deepEqual(room.guess("ivan", round(), "щось не те"), error("wrong_guess"));
    assert.equal(room.hostState().round!.guessedCount, 0);
    assert.deepEqual(room.guess("olia", round(), word()), error("forbidden"));

    assert.deepEqual(room.guess("ivan", round(), ` ${word().toUpperCase()} `), ok);
    assert.deepEqual(room.guess("ivan", round(), word()), error("already_answered"));
    const scores = Object.fromEntries(room.hostState().participants.map(({ name, score }) => [name, score]));
    assert.deepEqual(scores, { Іван: 75, Оля: 25, Петро: 0 });
    assert.equal(room.screenState().people.find(({ name }) => name === "Іван")!.hasAnswered, true);
  });

  test("коли вгадали всі, раунд завершується й записується", () => {
    room.control("next");
    const secret = word();
    room.guess("ivan", 0, secret);
    room.guess("petro", 0, secret);
    assert.equal(room.phase, "reveal");
    assert.equal(rounds.length, 1);
    const [saved] = rounds;
    assert.equal(saved!.drawerId, "olia");
    assert.equal(saved!.word, secret);
    assert.equal(saved!.guessedCount, 2);
    assert.deepEqual(saved!.scores.map(({ participantId, score }) => [participantId, score]), [
      ["ivan", 100],
      ["petro", 100],
      ["olia", 50],
    ]);
    // Запізніла здогадка не потрапляє до наступного раунду.
    room.control("next");
    assert.deepEqual(room.guess("olia", 0, secret), error("question_closed"));
  });

  test("малювати може лише той, чия черга, і лише поки йде раунд", () => {
    assert.equal(room.canDraw("olia"), false);
    room.control("next");
    assert.equal(room.canDraw("olia"), true);
    assert.equal(room.canDraw("ivan"), false);
    assert.equal(room.canDraw(HOST_AUTHOR), false);
    assert.equal(room.allowsNotes, false);
    room.control("pause");
    assert.equal(room.canDraw("olia"), false);
    assert.deepEqual(room.guess("ivan", 0, word()), error("question_paused"));
    room.control("resume");
    room.control("reveal");
    assert.equal(room.canDraw("olia"), false);
  });

  test("малюють по черзі, хто вийшов — пропускає, хто зайшов пізніше — в кінці", () => {
    room.board.startStroke("olia", "tab", { color: 0, size: 0, points: [[1, 1]] });
    room.control("next");
    // Перед раундом дошку очищено.
    assert.deepEqual(changes.at(-1), { type: "clear" });
    assert.equal(drawer(), "olia");
    room.add("marta", "Марта");
    room.connected("marta");
    room.disconnected("ivan");
    room.control("reveal");
    room.control("next");
    assert.equal(drawer(), "petro");
    assert.equal(room.hostState().round!.total, 4);
    room.control("reveal");
    room.control("next");
    assert.equal(drawer(), "marta");
    room.control("reveal");
    room.control("next");
    assert.equal(room.phase, "finished");
    assert.equal(room.isFinished, true);
  });

  test("два кола: кожен малює двічі", () => {
    room.stop();
    create(2);
    room.control("next");
    assert.equal(room.hostState().round!.total, 6);
  });

  test("якщо той, хто малює, зник, раунд завершується після очікування", async () => {
    room.control("next");
    // Перезавантаження сторінки: повернувся вчасно.
    room.disconnected("olia");
    room.connected("olia");
    await sleep(60);
    assert.equal(room.phase, "drawing");

    room.disconnected("olia");
    await sleep(60);
    assert.equal(room.phase, "reveal");
    assert.equal(rounds[0]!.guessedCount, 0);
    assert.deepEqual(rounds[0]!.scores, []);
  });

  test("перебрати багато слів поспіль не вийде", () => {
    room.control("next");
    for (let attempt = 0; attempt < 30; attempt++) room.guess("ivan", 0, `слово ${attempt}`);
    assert.deepEqual(room.guess("ivan", 0, word()), error("too_many_events"));
  });
});
