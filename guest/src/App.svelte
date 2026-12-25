<script lang="ts">
  import Board from "./Board.svelte";
  import Drawing from "./Drawing.svelte";
  import JoinForm from "./JoinForm.svelte";
  import Mistakes from "./Mistakes.svelte";
  import Poll from "./Poll.svelte";
  import Question from "./Question.svelte";
  import Ranking from "./Ranking.svelte";
  import { Room } from "./room.svelte.ts";
  import Wheel from "./Wheel.svelte";
  import Words from "./Words.svelte";
  import { loadDeviceKey, loadTabKey } from "./saved-key.ts";

  const room = new Room();
  // QR-код ведучого містить адресу з кодом: /?code=123456
  const linkCode = new URLSearchParams(location.search).get("code") ?? "";

  // Після перезавантаження вкладка повертається до своєї кімнати сама.
  // Якщо відкрили QR-код іншої кімнати, старий ключ не потрібен.
  const tabKey = loadTabKey();
  if (tabKey && (!linkCode || linkCode === tabKey.code)) room.connect(tabKey);

  const data = $derived(room.data);
</script>

{#if room.status === "outside"}
  <JoinForm {room} code={linkCode} previous={loadDeviceKey()} />
{:else if room.status === "closed"}
  <main class="center">
    <h1>Кімнату закрито</h1>
    {#if data?.activity === "quiz" && data.phase === "finished"}
      <p>{data.name}, ваше місце: {data.place}, бали: {data.score}.</p>
      <Mistakes items={data.mistakes} />
    {:else if data?.activity === "drawing" && data.phase !== "lobby"}
      <p>{data.name}, ваше місце: {data.place}, бали: {data.score}.</p>
    {/if}
    <p>Дякуємо за участь!</p>
    <button class="quiet" onclick={() => room.leave()}>Увійти до іншої кімнати</button>
  </main>
{:else if !data}
  <main class="center"><p>Підключення…</p></main>
{:else}
  <header>
    <span>{data.name}</span>
    {#if data.activity === "quiz" || data.activity === "drawing"}<span>Бали: {data.score}</span>{/if}
  </header>
  {#if room.status === "offline"}
    <p class="notice" role="status">Зв'язок зник. Підключаюся знову, нічого не втрачено.</p>
  {/if}

  {#if data.activity === "board"}
    <Board {room} />
  {:else if data.activity === "drawing"}
    <Drawing {room} {data} />
  {:else if data.activity === "words"}
    <Words {room} {data} />
  {:else if data.activity === "wheel"}
    <Wheel {room} {data} />
  {:else if data.activity === "poll"}
    {#if data.poll}
      {#key data.poll.index}
        <Poll {room} poll={data.poll} />
      {/key}
    {:else}
      <main class="center">
        <h1>Голосування</h1>
        <p>Ви в кімнаті. Зачекайте, доки ведучий поставить питання.</p>
        <p>Учасників: {data.participantCount}</p>
      </main>
    {/if}
  {:else if data.phase === "lobby"}
    <main class="center">
      <h1>{data.quizName}</h1>
      <p>Ви в кімнаті. Зачекайте, доки ведучий почне.</p>
      <p>Учасників: {data.participantCount}</p>
    </main>
  {:else if data.phase === "finished"}
    <main class="center">
      <h1>Ваше місце: {data.place}</h1>
      <p>Бали: {data.score}, учасників: {data.participantCount}</p>
      <Ranking items={data.top} name={data.name} />
      <Mistakes items={data.mistakes} />
    </main>
  {:else if data.question}
    <!-- key створює питання заново, коли змінився його номер. -->
    {#key data.question.index}
      <Question {room} {data} question={data.question} />
    {/key}
  {/if}
{/if}

<style>
  .center {
    margin: auto 0;
    display: grid;
    gap: 1.25rem;
    text-align: center;
  }

  header {
    display: flex;
    justify-content: space-between;
    gap: 1rem;
    color: var(--lilac);
    margin-bottom: 1.25rem;
  }

  .notice {
    background: var(--yellow);
    color: var(--ink);
    border-radius: 1rem;
    padding: 0.75rem 1rem;
    margin-bottom: 1.25rem;
  }
</style>
