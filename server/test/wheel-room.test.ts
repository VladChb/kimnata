import assert from "node:assert/strict";
import { beforeEach, describe, test } from "node:test";
import { SPIN_MS } from "@kimnata/shared/sessions";
import { WheelRoom } from "../src/wheel-room.ts";

const ok = { ok: true };
const error = (code: string) => ({ ok: false, error: code });

describe("колесо вибору", () => {
  let now: number;
  let winner: number;

  beforeEach(() => {
    now = 0;
    winner = 1;
  });

  function createRoom(options: string[] = []): WheelRoom {
    const info = { id: "r", code: "123456", userId: "u", options };
    const room = new WheelRoom(info, () => {}, () => now, () => winner);
    for (const [id, name] of [["olia", "Оля"], ["ivan", "Іван"], ["petro", "Петро"]] as const) {
      room.add(id, name);
      room.connected(id);
    }
    return room;
  }

  test("усі бачать той самий результат, а учасник дізнається, що випав він", () => {
    const room = createRoom();
    assert.deepEqual(room.control("next"), ok);
    for (const { spin } of [room.hostState(), room.screenState(), room.guestState("olia")]) {
      assert.equal(spin?.items[spin.winner], "Іван");
    }
    assert.equal(room.guestState("ivan").isMe, true);
    assert.equal(room.guestState("olia").isMe, false);
  });

  test("поки колесо крутиться, вдруге його не запустити", () => {
    const room = createRoom();
    room.control("next");
    now = SPIN_MS - 1;
    assert.deepEqual(room.control("next"), error("wrong_phase"));
    now = SPIN_MS;
    assert.deepEqual(room.control("next"), ok);
    assert.equal(room.hostState().spin?.index, 1);
  });

  test("офлайн-учасник не випадає, а результат від його виходу не змінюється", () => {
    const room = createRoom();
    room.disconnected("petro");
    room.control("next");
    room.disconnected("ivan");
    const { spin, items } = room.hostState();
    assert.deepEqual(spin?.items, ["Оля", "Іван"]);
    assert.equal(spin?.items[spin.winner], "Іван");
    assert.deepEqual(items, ["Оля"]);
    now = SPIN_MS;
    assert.deepEqual(room.control("next"), error("not_enough_players"));
  });

  test("список варіантів не залежить від учасників", () => {
    const room = createRoom(["Кіно", "Іван"]);
    room.control("next");
    assert.deepEqual(room.screenState().spin?.items, ["Кіно", "Іван"]);
    // Збіг варіанта з іменем не означає, що випав учасник.
    assert.equal(room.guestState("ivan").isMe, false);
  });

  test("справжній вибір завжди в межах списку і досягає кожного варіанта", () => {
    const seen = new Set<number>();
    const info = { id: "r", code: "123456", userId: "u", options: ["а", "б", "в"] };
    let time = 0;
    const room = new WheelRoom(info, () => {}, () => time);
    for (let i = 0; i < 300; i++) {
      room.control("next");
      seen.add(room.hostState().spin!.winner);
      time += SPIN_MS;
    }
    assert.deepEqual([...seen].sort(), [0, 1, 2]);
  });
});
