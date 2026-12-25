<script lang="ts">
  import type { GuestPollState } from "@kimnata/shared/sessions";
  import { optionColors } from "./colors.ts";
  import type { Room } from "./room.svelte.ts";

  interface Props {
    room: Room;
    poll: NonNullable<GuestPollState["poll"]>;
  }

  let { room, poll }: Props = $props();

  // Вибір, який ще не підтвердив сервер.
  let sending = $state<number | null>(null);
  const selected = $derived(sending ?? poll.vote);
  const total = $derived(poll.counts?.reduce((sum, count) => sum + count, 0) ?? 0);

  async function choose(option: number) {
    sending = option;
    await room.vote(poll.index, option);
    sending = null;
  }
</script>

<main>
  <h2>{poll.text}</h2>

  {#if poll.counts}
    <ul>
      {#each poll.options as option, index (index)}
        {@const count = poll.counts[index] ?? 0}
        <li>
          <div class="row">
            <span>{option}{index === poll.vote ? " (ваш голос)" : ""}</span>
            <span>{count}</span>
          </div>
          <div class="track">
            <div
              class="bar"
              style:background="var({optionColors[index]})"
              style:width="{total === 0 ? 0 : (count / total) * 100}%"
            ></div>
          </div>
        </li>
      {/each}
    </ul>
    <p role="status">Голосування завершено. Зачекайте на наступне.</p>
  {:else}
    <div class="options">
      {#each poll.options as option, index (index)}
        <button
          style:background="var({optionColors[index]})"
          class:faded={selected !== null && selected !== index}
          class:selected={selected === index}
          aria-pressed={selected === index}
          disabled={sending !== null}
          onclick={() => choose(index)}
        >
          <span>{option}</span>
          {#if selected === index}<span aria-hidden="true">✓</span>{/if}
        </button>
      {/each}
    </div>
    <p role="status">
      {poll.vote === null ? "Виберіть варіант." : "Голос прийнято. Його можна змінити, доки голосування триває."}
    </p>
  {/if}
  {#if room.error}<p role="alert">{room.error}</p>{/if}
</main>

<style>
  main,
  ul {
    display: grid;
    gap: 1.25rem;
  }

  ul {
    list-style: none;
    margin: 0;
    padding: 0;
  }

  .row {
    display: flex;
    justify-content: space-between;
    gap: 1rem;
    overflow-wrap: anywhere;
  }

  .track {
    height: 0.75rem;
    margin-top: 0.375rem;
    border-radius: 0.375rem;
    background: var(--purple);
    overflow: hidden;
  }

  .bar {
    height: 100%;
    border-radius: inherit;
  }
</style>
