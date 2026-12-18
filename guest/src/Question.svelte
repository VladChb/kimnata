<script lang="ts">
  import type { GuestState } from "@kimnata/shared/sessions";
  import Ranking from "./Ranking.svelte";
  import type { Room } from "./room.svelte.ts";

  interface Props {
    room: Room;
    data: GuestState;
    question: NonNullable<GuestState["question"]>;
  }

  let { room, data, question }: Props = $props();

  // Час рахує сервер. Сторінка лише показує, скільки лишилося від отриманого стану.
  let now = $state(performance.now());
  $effect(() => {
    const ticker = setInterval(() => (now = performance.now()), 200);
    return () => clearInterval(ticker);
  });
  const secondsLeft = $derived.by(() => {
    if (!question.timer) return 0;
    const { remainingMs, paused } = question.timer;
    const passed = paused ? 0 : Math.max(0, now - room.receivedAt);
    return Math.max(0, Math.ceil((remainingMs - passed) / 1000));
  });

  // Вибір, який ще не підтвердив сервер.
  let sending = $state<number | null>(null);
  const selected = $derived(question.answer ?? sending);

  async function choose(option: number) {
    sending = option;
    await room.answer(question.index, option);
    sending = null;
  }

  const colors = ["--coral", "--yellow", "--blue", "--lilac", "--cream", "--peach"];
</script>

<main>
  <div class="top">
    <span>Питання {question.index + 1} з {question.total}</span>
    {#if question.timer}
      <span class="timer" role="timer">{question.timer.paused ? "Пауза" : `${secondsLeft} с`}</span>
    {/if}
  </div>
  <h2>{question.text}</h2>

  <div class="options">
    {#each question.options as option, index (index)}
      {@const isCorrect = question.result?.correctOption === index}
      <button
        style:background="var({colors[index]})"
        class:faded={question.result ? !isCorrect && selected !== index : selected !== null && selected !== index}
        class:selected={selected === index}
        aria-pressed={selected === index}
        disabled={selected !== null || question.result !== null || question.timer?.paused}
        onclick={() => choose(index)}
      >
        <span>{option}</span>
        <!-- Не лише колір: позначку бачать і люди, які кольорів не розрізняють. -->
        {#if isCorrect}<span aria-label="правильна відповідь">✓</span>
        {:else if question.result && selected === index}<span aria-label="ваша відповідь">✗</span>{/if}
      </button>
    {/each}
  </div>

  <div role="status">
    {#if question.result}
      <h2>
        {#if question.answer === null}Ви не встигли відповісти
        {:else if question.answer === question.result.correctOption}Правильно! +{question.result.points}
        {:else}Неправильно{/if}
      </h2>
      {#if question.result.explanation}<p>{question.result.explanation}</p>{/if}
    {:else if question.answer !== null}
      <p>Відповідь прийнято. Чекаємо на решту.</p>
    {:else if question.timer?.paused}
      <p>Ведучий поставив гру на паузу.</p>
    {/if}
  </div>
  {#if room.error}<p role="alert">{room.error}</p>{/if}

  {#if question.result}
    <p>Ваше місце: {data.place} з {data.participantCount}</p>
    <Ranking items={data.top} name={data.name} />
  {/if}
</main>

<style>
  main {
    display: grid;
    gap: 1.25rem;
  }

  .top {
    display: flex;
    justify-content: space-between;
    align-items: center;
  }

  .timer {
    background: var(--purple);
    border-radius: 1rem;
    padding: 0.25rem 1rem;
    font-size: 1.375rem;
    font-weight: 600;
    font-variant-numeric: tabular-nums;
  }

  .options {
    display: grid;
    gap: 0.75rem;
  }

  .options button {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 1rem;
    text-align: left;
    overflow-wrap: anywhere;
  }

  .options .faded {
    opacity: 0.5;
  }

  .options .selected {
    outline: 4px solid white;
  }

  [role="status"] {
    display: grid;
    gap: 0.5rem;
  }
</style>
