<script lang="ts">
  import { SPIN_MS, type GuestWheelState } from "@kimnata/shared/sessions";
  import type { Room } from "./room.svelte.ts";

  let { room, data }: { room: Room; data: GuestWheelState } = $props();

  const spin = $derived(data.spin);

  // Результат уже відомий, але показуємо його тоді, коли зупиниться колесо
  // на великому екрані.
  let isSpinning = $state(false);
  $effect(() => {
    if (!spin) return;
    const left = SPIN_MS - spin.elapsedMs - (performance.now() - room.receivedAt);
    isSpinning = left > 0;
    const timer = setTimeout(() => (isSpinning = false), left);
    return () => clearTimeout(timer);
  });
</script>

<main role="status">
  {#if !spin}
    <h1>Колесо вибору</h1>
    <p>Ви в кімнаті. Зачекайте, доки ведучий крутне колесо.</p>
    <p>Учасників: {data.participantCount}</p>
  {:else if isSpinning}
    <h1>Колесо крутиться…</h1>
    <p>Дивіться на великий екран.</p>
  {:else if data.isMe}
    <h1>Випали ви!</h1>
  {:else}
    <h1>Випало: {spin.items[spin.winner]}</h1>
    <p>Зачекайте на наступний раз.</p>
  {/if}
</main>

<style>
  main {
    margin: auto 0;
    display: grid;
    gap: 1.25rem;
    text-align: center;
  }
</style>
