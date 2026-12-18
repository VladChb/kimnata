import { setTimeout as sleep } from "node:timers/promises";
import type { ErrorCode } from "@kimnata/shared";
import {
  templateEventSchema,
  type RunState,
  type RunStep,
  type Template,
  type TemplateRun,
} from "@kimnata/shared/templates";
import type pg from "pg";
import { listDevices } from "./devices.ts";
import { controllersOf, type Relay, type RelayServer } from "./relay.ts";
import { createRun, saveRun } from "./template-runs.ts";
import { listTemplates } from "./templates.ts";

interface ActiveRun {
  userId: string;
  policy: Template["offlinePolicy"];
  // null, доки запис журналу створюється.
  run: TemplateRun | null;
  // AbortController схожий на CancellationTokenSource у C#.
  abort: AbortController;
  // Стан, який отримає запуск після зупинки.
  stopState: RunState;
  // Завершується разом із запуском.
  finished: Promise<void>;
}

type StartReply = { ok: true; runId: string } | { ok: false; error: ErrorCode };
type StopReply = { ok: true } | { ok: false; error: ErrorCode };

export type TemplateRunner = ReturnType<typeof registerTemplateRunner>;

// Виконує шаблони: дії йдуть по черзі, кожна чекає на результат попередньої.
export function registerTemplateRunner(io: RelayServer, db: pg.Pool, relay: Relay, deviceWaitMs: number) {
  // Ключ: номер шаблону, тому той самий шаблон не запуститься двічі водночас.
  const active = new Map<string, ActiveRun>();

  function report(entry: ActiveRun, run: TemplateRun): void {
    const event = run.state === "running" ? "template:progress" : "template:finished";
    io.to(controllersOf(entry.userId)).emit(event, run);
  }

  // Збій журналу не має зупиняти шаблон посередині.
  async function save(run: TemplateRun): Promise<void> {
    try {
      await saveRun(db, run);
    } catch (error) {
      console.error("Не вдалося записати журнал шаблону:", error);
    }
  }

  // Виконує всі дії та повертає кінцевий стан запуску.
  async function runSteps(entry: ActiveRun, run: TemplateRun): Promise<RunState> {
    const { userId, policy } = entry;
    const { signal } = entry.abort;
    const isOffline = (step: RunStep) => !relay.isOnline(userId, step.deviceId);
    // Пристрої, на які вже даремно чекали: вдруге не чекаємо.
    const missing = new Set<string>();

    function setState(step: RunStep, state: RunStep["state"], error?: string): void {
      step.state = state;
      if (error) step.error = error;
      report(entry, run);
    }

    for (const [index, step] of run.steps.entries()) {
      // За правилом «скасувати» мають бути онлайн усі пристрої, які ще потрібні.
      const mustCancel = () => policy === "cancel" && run.steps.slice(index).some(isOffline);

      if (signal.aborted) return entry.stopState;
      if (mustCancel()) return "cancelled";

      if (step.delaySeconds > 0) {
        setState(step, "delay");
        // Зупинка перериває паузу помилкою, а причину перевіряємо нижче.
        await sleep(step.delaySeconds * 1000, undefined, { signal }).catch(() => {});
        if (signal.aborted) return entry.stopState;
        if (mustCancel()) return "cancelled";
      }

      if (isOffline(step) && policy === "wait" && !missing.has(step.deviceId)) {
        setState(step, "waiting");
        await relay.waitForPc(step.deviceId, deviceWaitMs, signal);
        if (signal.aborted) return entry.stopState;
        if (isOffline(step)) missing.add(step.deviceId);
      }

      if (isOffline(step)) {
        setState(step, "skipped", "device_offline");
      } else {
        setState(step, "running");
        const result = await relay.execute(userId, step.deviceId, step.action);
        setState(step, result.ok ? "done" : "failed", result.error);
        const isLost = result.error === "device_offline" && !signal.aborted;
        if (policy === "cancel" && isLost) return "cancelled";
      }
      await save(run);
    }
    return "finished";
  }

  async function finish(entry: ActiveRun, run: TemplateRun): Promise<void> {
    const state = await runSteps(entry, run);
    for (const step of run.steps) {
      if (["done", "failed", "skipped"].includes(step.state)) continue;
      step.state = "skipped";
      // Показує, через який саме пристрій запуск скасовано.
      if (state === "cancelled" && !relay.isOnline(entry.userId, step.deviceId)) {
        step.error = "device_offline";
      }
    }
    run.state = state;
    run.finishedAt = new Date();
    await save(run);
    active.delete(run.templateId);
    report(entry, run);
  }

  async function start(userId: string, templateId: string, scheduled = false): Promise<StartReply> {
    const [template] = await listTemplates(db, userId, templateId);
    if (!template) return { ok: false, error: "template_not_found" };
    if (template.actions.length === 0) return { ok: false, error: "template_empty" };
    const devices = await listDevices(db, userId);

    // Між перевіркою і записом немає await, тому другий запит сюди не втрутиться.
    if (active.has(template.id)) return { ok: false, error: "template_running" };
    const entry: ActiveRun = {
      userId,
      policy: template.offlinePolicy,
      run: null,
      abort: new AbortController(),
      stopState: "stopped",
      finished: Promise.resolve(),
    };
    active.set(template.id, entry);

    const steps = template.actions.map((action): RunStep => ({
      ...action,
      deviceName: devices.find((device) => device.id === action.deviceId)?.name ?? "Пристрій",
      state: "pending",
    }));
    try {
      const run = await createRun(db, template.id, steps, scheduled);
      entry.run = run;
      report(entry, run);
      entry.finished = finish(entry, run);
      return { ok: true, runId: run.id };
    } catch (error) {
      active.delete(template.id);
      throw error;
    }
  }

  function stop(entry: ActiveRun, state: RunState): void {
    entry.stopState = state;
    entry.abort.abort();
  }

  function stopByOwner(userId: string, templateId: string): StopReply {
    const entry = active.get(templateId);
    if (entry?.userId !== userId) return { ok: false, error: "template_not_running" };
    stop(entry, "stopped");
    return { ok: true };
  }

  io.on("connection", (socket) => {
    const { client } = socket.data;

    function handle(
      event: string,
      handler: (userId: string, templateId: string) => Promise<StartReply> | StopReply,
    ): void {
      socket.on(event, async (data: unknown, ack: unknown) => {
        const reply = typeof ack === "function" ? ack : () => {};
        if (client.role !== "controller") return reply({ ok: false, error: "forbidden" });
        const event = templateEventSchema.safeParse(data);
        if (!event.success) return reply({ ok: false, error: "invalid_data" });
        try {
          reply(await handler(client.userId, event.data.templateId));
        } catch (error) {
          console.error("Не вдалося запустити шаблон:", error);
          reply({ ok: false, error: "internal_error" });
        }
      });
    }

    handle("template:run", start);
    handle("template:stop", stopByOwner);

    // Після перепідключення пульт бачить запуски, які ще тривають.
    if (client.role !== "controller") return;
    for (const { userId, run } of active.values()) {
      if (userId === client.userId && run) socket.emit("template:progress", run);
    }
  });

  return {
    start,

    // Запуск, який триває зараз. Його стан новіший за журнал у базі.
    findActive(templateId: string): TemplateRun | undefined {
      return active.get(templateId)?.run ?? undefined;
    },

    templateRemoved(templateId: string): void {
      const entry = active.get(templateId);
      if (entry) stop(entry, "stopped");
    },

    // Перед зупинкою сервера: нові дії не починаються.
    interruptAll(): void {
      for (const entry of active.values()) stop(entry, "interrupted");
    },

    // Чекає, доки всі запуски потраплять у журнал.
    async flush(): Promise<void> {
      await Promise.all([...active.values()].map((entry) => entry.finished));
    },
  };
}
