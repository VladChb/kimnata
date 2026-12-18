<script lang="ts">
  import type { Room } from "./room.svelte.ts";
  import type { SavedKey } from "./saved-key.ts";

  interface Props {
    room: Room;
    code: string;
    // Учасник, який уже заходив із цього пристрою.
    previous: SavedKey | null;
  }

  let { room, code: initialCode, previous }: Props = $props();
  // svelte-ignore state_referenced_locally
  let code = $state(initialCode);
  let name = $state("");
  let isSending = $state(false);

  async function submit(event: SubmitEvent) {
    event.preventDefault();
    isSending = true;
    // Код часто диктують або копіюють із пробілом: «123 456».
    await room.join(code.replace(/\s/g, ""), name.trim());
    isSending = false;
  }
</script>

<main>
  <h1>Вхід до кімнати</h1>
  {#if previous && (!initialCode || initialCode === previous.code)}
    <button class="quiet" onclick={() => room.connect(previous)}>
      Продовжити як {previous.name}
    </button>
  {/if}
  <form onsubmit={submit}>
    <label>
      Код кімнати
      <input
        class="code"
        bind:value={code}
        inputmode="numeric"
        autocomplete="off"
        placeholder="000000"
        maxlength="8"
        required
      />
    </label>
    <label>
      Ваше ім'я
      <input bind:value={name} autocomplete="nickname" maxlength="20" required />
    </label>
    <button disabled={isSending}>Увійти</button>
  </form>
  {#if room.error}<p role="alert">{room.error}</p>{/if}
</main>

<style>
  main,
  form,
  label {
    display: grid;
    gap: 1.25rem;
  }

  main {
    margin: auto 0;
  }

  label {
    gap: 0.5rem;
  }

  .code {
    font-size: 1.75rem;
    letter-spacing: 0.2em;
    font-variant-numeric: tabular-nums;
  }
</style>
