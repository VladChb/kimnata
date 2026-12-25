import assert from "node:assert/strict";
import { beforeEach, describe, test } from "node:test";
import { PollRoom, type SavedPoll } from "../src/poll-room.ts";

const lunch = { text: "Що на обід?", options: ["Борщ", "Піца", "Суші"] };
const ok = { ok: true };
const error = (code: string) => ({ ok: false, error: code });

describe("правила голосування", () => {
  let room: PollRoom;
  let saved: SavedPoll[];

  beforeEach(() => {
    saved = [];
    room = new PollRoom({ id: "r", code: "123456", userId: "u" }, () => {}, (poll) => saved.push(poll));
    room.add("olia", "Оля");
    room.add("ivan", "Іван");
  });

  test("голос можна змінити, і враховується лише останній", () => {
    room.start(lunch);
    assert.deepEqual(room.vote("olia", 0, 0), ok);
    assert.deepEqual(room.vote("olia", 0, 2), ok);
    assert.deepEqual(room.vote("ivan", 0, 1), ok);
    assert.equal(room.guestState("olia").poll?.vote, 2);
    assert.deepEqual(room.control("reveal"), ok);
    assert.deepEqual(saved, [{ index: 0, ...lunch, counts: [0, 1, 1] }]);
  });

  test("розподіл голосів до завершення не бачить ніхто", () => {
    room.start(lunch);
    room.vote("olia", 0, 1);
    const states = () => [room.hostState(), room.screenState(), room.guestState("ivan")];
    for (const { poll } of states()) assert.equal(poll?.counts, null);
    // Видно лише, хто вже проголосував.
    assert.deepEqual(room.screenState().people, [
      { name: "Оля", hasAnswered: true },
      { name: "Іван", hasAnswered: false },
    ]);
    room.control("reveal");
    for (const { poll } of states()) assert.deepEqual(poll?.counts, [0, 1, 0]);
    // Чужий вибір не потрапляє ні до кого й після завершення.
    assert.equal(room.guestState("ivan").poll?.vote, null);
    assert.doesNotMatch(JSON.stringify([room.hostState(), room.screenState()]), /vote/);
  });

  test("голос приймається лише у відкрите голосування й за наявний варіант", () => {
    assert.deepEqual(room.vote("olia", 0, 0), error("poll_closed"));
    room.start(lunch);
    assert.deepEqual(room.vote("olia", 0, 3), error("invalid_data"));
    room.control("reveal");
    assert.deepEqual(room.vote("olia", 0, 0), error("poll_closed"));
    room.start({ text: "Коли?", options: ["Зараз", "Потім"] });
    // Голос, що запізнився, не потрапляє до наступного голосування.
    assert.deepEqual(room.vote("olia", 0, 0), error("poll_closed"));
    assert.deepEqual(room.vote("olia", 1, 0), ok);
  });

  test("нове голосування починається лише після завершення попереднього і з нуля", () => {
    room.start(lunch);
    room.vote("olia", 0, 0);
    assert.deepEqual(room.start(lunch), error("wrong_phase"));
    room.control("reveal");
    assert.deepEqual(room.control("reveal"), error("wrong_phase"));
    assert.deepEqual(room.start(lunch), ok);
    assert.equal(room.hostState().poll?.index, 1);
    assert.ok(room.hostState().participants.every(({ hasAnswered }) => !hasAnswered));
  });

  test("команди вікторини в голосуванні не діють", () => {
    room.start(lunch);
    for (const command of ["next", "pause", "resume", "extend"] as const) {
      assert.deepEqual(room.control(command), error("wrong_phase"));
    }
  });
});
