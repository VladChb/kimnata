<script lang="ts">
  import type { GuestDrawingState } from "@kimnata/shared/sessions";
  import Board from "./Board.svelte";
  import Ranking from "./Ranking.svelte";
  import type { Room } from "./room.svelte.ts";

  let { room, data }: { room: Room; data: GuestDrawingState } = $props();

  const round = $derived(data.round);
  // Малювати можна лише у свою чергу й поки таймер іде.
  const canDraw = $derived(data.phase === "drawing" && !!round?.isDrawer && !round.timer?.paused);
  const canGuess = $derived(data.phase === "drawing" && !!round && !round.isDrawer && !round.hasGuessed);

  // Час рахує сервер, сторінка лише показує, скільки лишилося.
  let now = $state(performance.now());
  $effect(() => {
    const ticker = setInterval(() => (now = performance.now()), 200);
    return () => clearInterval(ticker);
  });
  const secondsLeft = $derived.by(() => {
    if (!round?.timer) return 0;
    const { remainingMs, paused } = round.timer;
    const passed = paused ? 0 : Math.max(0, now - room.receivedAt);
    return Math.max(0, Math.ceil((remainingMs - passed) / 1000));
  });

  let guess = $state("");
  let sending = $state(false);

  async function send(event: SubmitEvent): Promise<void> {
    event.preventDefault();
    const text = guess.trim();
    if (!text || !round) return;
    sending = true;
    await room.guess(round.index, text);
    sending = false;
    guess = "";
  }
</script>

{#if data.phase === "lobby"}
  <main class="center">
    <h1>Вгадай малюнок</h1>
    <p>Ви в кімнаті. Учасники малюватимуть по черзі, а решта вгадуватиме слово.</p>
    <p>Учасників: {data.participantCount}</p>
  </main>
{:else if data.phase === "finished" || !round}
  <main class="center">
    <h1>Ваше місце: {data.place}</h1>
    <p>Бали: {data.score}, учасників: {data.participantCount}</p>
    <Ranking items={data.top} name={data.name} />
  </main>
{:else}
  <div class="game">
    <!-- Один рядок над дошкою, щоб на телефоні боком дошка була більшою. -->
    <div class="top">
      <span>Раунд {round.index + 1} з {round.total}</span>
      <div role="status" class="status">
      {#if data.phase === "reveal"}
        <h2>Це було слово: {round.word}</h2>
        {#if round.isDrawer}<p>Ваш малюнок вгадали: {round.guessedCount}</p>
        {:else if round.hasGuessed}<p>Ви вгадали! +{round.points}</p>
        {:else}<p>Ви не вгадали цього разу.</p>{/if}
      {:else if round.isDrawer}
        <h2>Намалюйте: {round.word}</h2>
        <p>Без букв і цифр. Вгадали: {round.guessedCount}</p>
      {:else if round.hasGuessed}
        <h2>Правильно! +{round.points}</h2>
        <p>Чекаємо, доки вгадають інші.</p>
      {:else}
        <h2>Малює {round.drawer}</h2>
        {#if round.timer?.paused}<p>Ведучий поставив гру на паузу.</p>{/if}
      {/if}
      <!-- Тут, а не під дошкою: на телефоні боком під дошку не видно. -->
      {#if room.error && !canDraw}<p role="alert">{room.error}</p>{/if}
      </div>
      {#if round.timer}
        <span class="timer" role="timer">{round.timer.paused ? "Пауза" : `${secondsLeft} с`}</span>
      {/if}
    </div>

    {#if canGuess}
      <form class="guess" onsubmit={send}>
        <input bind:value={guess} maxlength={40} placeholder="Ваша відповідь" aria-label="Ваша відповідь" />
        <button disabled={sending || !guess.trim() || round.timer?.paused}>Вгадати</button>
      </form>
    {/if}

    <Board {room} {canDraw} allowsNotes={false} />

    {#if data.phase === "reveal"}
      <p>Ваше місце: {data.place} з {data.participantCount}</p>
      <Ranking items={data.top} name={data.name} />
    {/if}
  </div>
{/if}

<style>
  .center {
    margin: auto 0;
    display: grid;
    gap: 1.25rem;
    text-align: center;
  }

  .game {
    display: grid;
    gap: 0.5rem;
    /* Рядок раунду над дошкою: 8rem, як на спільній дошці, і ще 3rem. */
    --board-reserved: 11rem;
  }

  .top {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 0.75rem;
  }

  .timer {
    background: var(--purple);
    border-radius: 1rem;
    padding: 0.25rem 1rem;
    font-size: 1.375rem;
    font-weight: 600;
    font-variant-numeric: tabular-nums;
  }

  .status {
    flex: 1;
    text-align: center;
  }

  .status h2 {
    margin: 0;
    font-size: 1.125rem;
  }

  .status p {
    margin: 0;
    font-size: 0.875rem;
  }

  .guess {
    display: flex;
    gap: 0.5rem;
  }

  .guess input {
    flex: 1;
    min-width: 0;
  }

  /* Загальний стиль робить кнопки на всю ширину, а тут вона поруч із полем. */
  .guess button {
    width: auto;
  }
</style>
