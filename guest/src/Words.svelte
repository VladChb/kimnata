<script lang="ts">
  import type { GuestWordsState } from "@kimnata/shared/sessions";
  import type { Room } from "./room.svelte.ts";

  let { room, data }: { room: Room; data: GuestWordsState } = $props();

  const left = $derived(data.maxWords - data.myWords.length);
  let text = $state("");
  let sending = $state(false);

  async function send(event: SubmitEvent): Promise<void> {
    event.preventDefault();
    const word = text.trim();
    if (!word) return;
    sending = true;
    await room.sendWord(word);
    sending = false;
    // Після помилки слово лишається в полі, щоб його можна було виправити.
    if (!room.error) text = "";
  }
</script>

<main>
  <h2>{data.topic}</h2>

  {#if !data.isOpen}
    <p role="status">Збір слів завершено. Дивіться на великий екран.</p>
  {:else if left > 0}
    <form onsubmit={send}>
      <input bind:value={text} maxlength={30} placeholder="Ваше слово" aria-label="Ваше слово" />
      <button disabled={sending || !text.trim()}>Надіслати</button>
    </form>
    <p role="status">Можна надіслати ще: {left}. Імені біля слова не буде.</p>
  {:else}
    <p role="status">Усі ваші слова прийнято. Дякуємо!</p>
  {/if}
  {#if room.error}<p role="alert">{room.error}</p>{/if}

  {#if data.myWords.length > 0}
    <ul aria-label="Ваші слова">
      {#each data.myWords as word (word)}<li>{word}</li>{/each}
    </ul>
  {/if}
</main>

<style>
  main,
  form {
    display: grid;
    gap: 1.25rem;
  }

  ul {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-wrap: wrap;
    gap: 0.5rem;
  }

  li {
    background: var(--purple);
    border-radius: 1rem;
    padding: 0.375rem 1rem;
    overflow-wrap: anywhere;
  }
</style>
