import type pg from "pg";

export interface Moment {
  minute: string; // «2026-12-18 23:00»
  time: string; // «23:00»
  weekday: number; // 1 — понеділок, 7 — неділя
}

// Переводить час сервера в місцевий. Перехід на літній час враховує Intl.
// Невідомий часовий пояс одразу дає помилку.
export function createClock(timeZone: string): (date: Date) => Moment {
  // Шведський формат дати збігається з ISO: «2026-12-18 23:00».
  const format = new Intl.DateTimeFormat("sv-SE", { timeZone, dateStyle: "short", timeStyle: "short" });
  return (date) => {
    const minute = format.format(date);
    const [day, time] = minute.split(" ") as [string, string];
    // getUTCDay() повертає 0 для неділі.
    return { minute, time, weekday: new Date(`${day}T00:00:00Z`).getUTCDay() || 7 };
  };
}

// Повертає шаблони, яким час запускатися, і одразу позначає цю хвилину.
// Перевірка й позначка в одному запиті, тому двічі шаблон не запуститься.
export async function claimDue(
  db: pg.Pool | pg.ClientBase,
  { minute, time, weekday }: Moment,
): Promise<{ templateId: string; userId: string }[]> {
  const result = await db.query<{ templateId: string; userId: string }>(
    `UPDATE template_schedules s SET last_minute = $1
     FROM templates t
     WHERE t.id = s.template_id AND s.enabled AND s.time = $2 AND $3 = ANY(s.days)
       AND s.last_minute IS DISTINCT FROM $1
     RETURNING t.id AS "templateId", t.user_id AS "userId"`,
    [minute, time, weekday],
  );
  return result.rows;
}

type Start = (userId: string, templateId: string, scheduled: boolean) => Promise<{ ok: boolean; error?: string }>;

// Перевіряє розклад кілька разів на хвилину. Якщо сервер у цю хвилину
// не працював, запуск пропускаємо: пізно вимкнений ПК був би несподіванкою.
export function startScheduler(db: pg.Pool, timeZone: string, start: Start): { stop(): void } {
  const clock = createClock(timeZone);

  async function check(): Promise<void> {
    try {
      for (const { userId, templateId } of await claimDue(db, clock(new Date()))) {
        const reply = await start(userId, templateId, true);
        if (!reply.ok) console.warn(`Шаблон ${templateId} за розкладом не запущено: ${reply.error}`);
      }
    } catch (error) {
      console.error("Не вдалося перевірити розклад:", error);
    }
  }

  const timer = setInterval(() => void check(), 5000);
  return { stop: () => clearInterval(timer) };
}
