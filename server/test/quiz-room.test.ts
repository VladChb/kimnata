import assert from "node:assert/strict";
import { beforeEach, describe, test } from "node:test";
import { countPoints, prepareQuestions, QuizRoom, type SavedAnswer } from "../src/quiz-room.ts";

const questions = [
  { text: "Столиця Франції?", options: ["Ліон", "Париж", "Ніцца"], correctOption: 1, explanation: "На Сені" },
  { text: "2 + 2?", options: ["4", "5"], correctOption: 0, explanation: "" },
];

describe("правила вікторини", () => {
  let room: QuizRoom;
  let time: number;
  let saved: { index: number; answers: SavedAnswer[] }[];

  beforeEach(() => {
    time = 0;
    saved = [];
  });

  function open(showNames = true): QuizRoom {
    room = new QuizRoom(
      { id: "r", code: "123456", userId: "u", quizName: "Тест", secondsPerQuestion: 10, showNames },
      questions,
      { changed: () => {}, revealed: (index, answers) => saved.push({ index, answers }) },
      () => time,
    );
    room.add("olia", "Оля");
    room.add("ivan", "Іван");
    return room;
  }

  const phase = () => room.phase;
  const ok = { ok: true };
  const error = (code: string) => ({ ok: false, error: code });

  test("швидша правильна відповідь дає більше балів, неправильна нуль", () => {
    assert.equal(countPoints(true, 0, 10_000), 1000);
    assert.equal(countPoints(true, 5_000, 10_000), 750);
    assert.equal(countPoints(true, 10_000, 10_000), 500);
    assert.equal(countPoints(false, 0, 10_000), 0);
  });

  test("бали рахуються після питання, а рейтинг має спільні місця", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open();
    room.add("petro", "Петро");
    assert.deepEqual(room.control("next"), ok);
    time = 2000;
    assert.deepEqual(room.answer("olia", 0, 1), ok);
    // До завершення питання ніхто не знає, чи відповідь правильна.
    assert.equal(room.guestState("olia").score, 0);
    assert.deepEqual(room.answer("ivan", 0, 0), ok);
    assert.equal(phase(), "question");
    assert.deepEqual(room.answer("petro", 0, 2), ok);
    // Відповіли всі, тому питання завершилося раніше.
    assert.equal(phase(), "reveal");

    const places = room.hostState().participants.map(({ name, score, place }) => [name, score, place]);
    assert.deepEqual(places, [["Оля", 900, 1], ["Іван", 0, 2], ["Петро", 0, 2]]);
    assert.deepEqual(room.hostState().question?.counts, [1, 1, 1]);
    assert.equal(saved[0]?.index, 0);
    assert.deepEqual(saved[0]?.answers[0], { participantId: "olia", option: 1, elapsedMs: 2000, points: 900, score: 900 });
  });

  test("учасник не бачить правильної відповіді до завершення питання", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open().control("next");
    room.answer("olia", 0, 0);
    for (const id of ["olia", "ivan"]) {
      const state = JSON.stringify(room.guestState(id));
      assert.doesNotMatch(state, /correctOption|explanation|На Сені|counts/);
    }
    room.control("reveal");
    assert.deepEqual(room.guestState("ivan").question?.result, {
      correctOption: 1,
      explanation: "На Сені",
      points: 0,
    });
  });

  test("час завершує питання сам, а пізня відповідь не приймається", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open().control("next");
    time = 10_000;
    // Таймер ще не спрацював, але час уже вийшов.
    assert.deepEqual(room.answer("olia", 0, 1), error("question_closed"));
    t.mock.timers.tick(10_000);
    assert.equal(phase(), "reveal");
    assert.deepEqual(room.answer("olia", 0, 1), error("question_closed"));
  });

  test("пауза зупиняє час, а додатковий час продовжує питання", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open().control("next");
    const pass = (ms: number) => {
      time += ms;
      t.mock.timers.tick(ms);
    };
    pass(4000);
    assert.deepEqual(room.control("pause"), ok);
    assert.deepEqual(room.control("pause"), error("wrong_phase"));
    pass(60_000);
    assert.equal(phase(), "question");
    assert.deepEqual(room.answer("olia", 0, 1), error("question_paused"));
    assert.deepEqual(room.guestState("olia").question?.timer, { remainingMs: 6000, paused: true });

    assert.deepEqual(room.control("extend"), ok);
    assert.deepEqual(room.control("resume"), ok);
    assert.deepEqual(room.guestState("olia").question?.timer, { remainingMs: 21_000, paused: false });
    pass(20_999);
    assert.equal(phase(), "question");
    pass(1);
    assert.equal(phase(), "reveal");
  });

  test("відповідь одна, лише на поточне питання й лише з наявних варіантів", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open();
    assert.deepEqual(room.answer("olia", 0, 1), error("question_closed"));
    room.control("next");
    assert.deepEqual(room.answer("olia", 1, 0), error("question_closed"));
    assert.deepEqual(room.answer("olia", 0, 3), error("invalid_data"));
    assert.deepEqual(room.answer("olia", 0, 0), ok);
    assert.deepEqual(room.answer("olia", 0, 1), error("already_answered"));
    assert.equal(room.guestState("olia").question?.answer, 0);
  });

  test("подвійне натискання «далі» не пропускає питання", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open();
    assert.deepEqual(room.control("pause"), error("wrong_phase"));
    assert.deepEqual(room.control("next"), ok);
    assert.deepEqual(room.control("next"), error("wrong_phase"));
    room.control("reveal");
    assert.deepEqual(room.control("reveal"), error("wrong_phase"));
    room.control("next");
    assert.equal(room.guestState("olia").question?.index, 1);
    room.control("reveal");
    room.control("next");
    assert.equal(phase(), "finished");
    assert.deepEqual(room.control("next"), error("wrong_phase"));
  });

  test("великий екран не показує правильної відповіді до завершення питання", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open().control("next");
    room.answer("olia", 0, 1);
    const before = room.screenState();
    assert.doesNotMatch(JSON.stringify(before), /correctOption|На Сені|counts/);
    assert.deepEqual(before.people, [{ name: "Оля", hasAnswered: true }, { name: "Іван", hasAnswered: false }]);
    room.control("reveal");
    assert.deepEqual(room.screenState().question?.result, {
      correctOption: 1,
      explanation: "На Сені",
      counts: [0, 1, 0],
    });
  });

  test("учасник бачить власні помилки лише після останнього питання", (t) => {
    t.mock.timers.enable({ apis: ["setTimeout"] });
    open().control("next");
    room.answer("olia", 0, 2);
    room.control("reveal");
    assert.deepEqual(room.guestState("olia").mistakes, []);
    room.control("next");
    room.answer("olia", 1, 0);
    room.control("reveal");
    room.control("next");
    const first = { text: "Столиця Франції?", correctAnswer: "Париж", explanation: "На Сені" };
    assert.deepEqual(room.guestState("olia").mistakes, [{ ...first, answer: "Ніцца" }]);
    assert.deepEqual(room.guestState("ivan").mistakes.map(({ answer }) => answer), [null, null]);
  });

  test("сховані імена не потрапляють до інших учасників", () => {
    open(false);
    assert.doesNotMatch(JSON.stringify(room.screenState()), /Оля|Іван/);
    assert.deepEqual(room.guestState("olia").top, []);
    assert.doesNotMatch(JSON.stringify(room.guestState("olia")), /Іван/);
  });

  test("ім'я в кімнаті унікальне без урахування регістру", () => {
    open();
    assert.ok(room.hasName("ОЛЯ"));
    assert.ok(!room.hasName("Олена"));
  });

  test("перемішування зберігає питання, варіанти й правильну відповідь", () => {
    const many = Array.from({ length: 30 }, (_, i) => ({
      text: `Питання ${i}`,
      options: ["а", "б", "в", `правильна ${i}`],
      correctOption: 3,
      explanation: "",
    }));
    const input = { quizId: "", questionCount: 20, secondsPerQuestion: 10, showNames: true };
    const mixed = prepareQuestions(many, { ...input, shuffleQuestions: true, shuffleOptions: true });
    assert.equal(new Set(mixed.map(({ text }) => text)).size, 20);
    for (const { text, options, correctOption } of mixed) {
      assert.equal(options[correctOption], text.replace("Питання", "правильна"));
      assert.equal(new Set(options).size, 4);
    }
    const plain = prepareQuestions(many, { ...input, shuffleQuestions: false, shuffleOptions: false });
    assert.deepEqual(plain, many.slice(0, 20));
  });
});
