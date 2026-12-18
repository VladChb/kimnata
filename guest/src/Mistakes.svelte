<script lang="ts">
  import type { Mistake } from "@kimnata/shared/sessions";

  let { items }: { items: Mistake[] } = $props();
</script>

<section>
  {#if items.length === 0}
    <p>Усі відповіді правильні!</p>
  {:else}
    <h2>Варто повторити</h2>
    {#each items as { text, answer, correctAnswer, explanation }, index (index)}
      <article>
        <strong>{text}</strong>
        <p>{answer === null ? "Ви не відповіли" : `Ваша відповідь: ${answer}`}</p>
        <p>Правильна відповідь: {correctAnswer}</p>
        {#if explanation}<p class="explanation">{explanation}</p>{/if}
      </article>
    {/each}
  {/if}
</section>

<style>
  section {
    display: grid;
    gap: 0.75rem;
    text-align: left;
  }

  article {
    display: grid;
    gap: 0.5rem;
    background: var(--cream);
    color: var(--ink);
    border-radius: 1.25rem;
    padding: 1rem 1.25rem;
    overflow-wrap: anywhere;
  }

  .explanation {
    border-top: 1px solid var(--lilac);
    padding-top: 0.5rem;
  }
</style>
