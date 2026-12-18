<script lang="ts">
  import type { Ranked } from "@kimnata/shared/sessions";

  interface Props {
    items: Ranked[];
    // Ім'я цього учасника, щоб виділити його рядок.
    name: string;
  }

  let { items, name }: Props = $props();
</script>

<!-- Svelte виводить {item.name} як текст, тому HTML в імені не спрацює. -->
{#if items.length > 0}
  <ol>
    {#each items as item (item.name)}
      <li class:me={item.name === name}>
        <span>{item.place}. {item.name}</span>
        <span>{item.score}</span>
      </li>
    {/each}
  </ol>
{/if}

<style>
  ol {
    list-style: none;
    margin: 0;
    padding: 0;
    display: grid;
    gap: 0.5rem;
    text-align: left;
  }

  li {
    display: flex;
    justify-content: space-between;
    gap: 1rem;
    background: var(--purple);
    border-radius: 1rem;
    padding: 0.5rem 1rem;
    overflow-wrap: anywhere;
  }

  .me {
    background: var(--peach);
    color: var(--ink);
    font-weight: 600;
  }
</style>
