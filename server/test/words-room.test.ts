import assert from "node:assert/strict";
import { beforeEach, describe, test } from "node:test";
import type { CloudWord } from "@kimnata/shared/sessions";
import { MAX_WORDS_EACH, WordsRoom } from "../src/words-room.ts";

const ok = { ok: true };
const error = (code: string) => ({ ok: false, error: code });

describe("правила хмари слів", () => {
  let room: WordsRoom;
  let saved: CloudWord[][];

  beforeEach(() => {
    saved = [];
    const info = { id: "r", code: "123456", userId: "u", topic: "Улюблене місто?" };
    room = new WordsRoom(info, () => {}, (words) => saved.push(words));
    room.add("olia", "Оля");
    room.add("ivan", "Іван");
  });

  test("однакові слова рахуються разом, а найчастіші йдуть першими", () => {
    assert.deepEqual(room.send("olia", "Львів"), ok);
    assert.deepEqual(room.send("olia", "Нове  місто"), ok);
    assert.deepEqual(room.send("ivan", "нове місто"), ok);
    assert.deepEqual(room.hostState().words, [
      { text: "Нове місто", count: 2 },
      { text: "Львів", count: 1 },
    ]);
  });

  test("одне слово від учасника рахується один раз, а слів не більше межі", () => {
    room.send("olia", "Київ");
    assert.deepEqual(room.send("olia", "КИЇВ"), error("already_answered"));
    for (let i = 1; i < MAX_WORDS_EACH; i++) assert.deepEqual(room.send("olia", `місто ${i}`), ok);
    assert.deepEqual(room.send("olia", "ще одне"), error("too_many_words"));
    assert.deepEqual(room.send("ivan", "ще одне"), ok);
  });

  test("прибране слово зникає в усіх, і надіслати його знову не можна", () => {
    room.send("olia", "Погане");
    room.send("ivan", "погане");
    assert.deepEqual(room.removeWord("ПОГАНЕ"), ok);
    assert.deepEqual(room.screenState().words, []);
    assert.deepEqual(room.guestState("olia").myWords, []);
    assert.deepEqual(room.send("ivan", "Погане"), error("word_removed"));
    assert.deepEqual(room.removeWord("Погане"), error("word_not_found"));
  });

  test("після завершення слів не приймаємо, а прибране зникає і з результатів", () => {
    room.send("olia", "Київ");
    room.send("ivan", "Погане");
    assert.deepEqual(room.control("next"), error("wrong_phase"));
    assert.deepEqual(room.control("reveal"), ok);
    assert.equal(room.isFinished, true);
    assert.deepEqual(room.send("ivan", "Львів"), error("words_closed"));
    assert.deepEqual(room.control("reveal"), error("wrong_phase"));
    room.removeWord("Погане");
    assert.deepEqual(saved.at(-1), [{ text: "Київ", count: 1 }]);
  });

  test("учасник бачить лише власні слова, і ніхто не бачить, хто що надіслав", () => {
    room.send("olia", "Таємниця");
    assert.doesNotMatch(JSON.stringify(room.guestState("ivan")), /Таємниця/);
    for (const { words } of [room.hostState(), room.screenState()]) {
      assert.deepEqual(words, [{ text: "Таємниця", count: 1 }]);
    }
  });
});
