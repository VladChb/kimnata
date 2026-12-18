import type { RunStep, TemplateRun } from "@kimnata/shared/templates";
import type pg from "pg";

const keptRuns = 50;
const columns = `id, template_id AS "templateId", state, steps, scheduled,
  started_at AS "startedAt", finished_at AS "finishedAt"`;

// Створює запис журналу й прибирає найстаріші записи цього шаблону.
export async function createRun(
  db: pg.Pool,
  templateId: string,
  steps: RunStep[],
  scheduled: boolean,
): Promise<TemplateRun> {
  const result = await db.query<TemplateRun>(
    `INSERT INTO template_runs (template_id, state, steps, scheduled)
     VALUES ($1, 'running', $2, $3) RETURNING ${columns}`,
    [templateId, JSON.stringify(steps), scheduled],
  );
  await db.query(
    `DELETE FROM template_runs WHERE template_id = $1 AND id NOT IN (
       SELECT id FROM template_runs WHERE template_id = $1 ORDER BY started_at DESC LIMIT ${keptRuns}
     )`,
    [templateId],
  );
  return result.rows[0]!;
}

export async function saveRun(db: pg.Pool, run: TemplateRun): Promise<void> {
  await db.query("UPDATE template_runs SET state = $1, steps = $2, finished_at = $3 WHERE id = $4", [
    run.state,
    JSON.stringify(run.steps),
    run.finishedAt,
    run.id,
  ]);
}

// Найновіші запуски йдуть першими.
export async function listRuns(db: pg.Pool, templateId: string): Promise<TemplateRun[]> {
  const result = await db.query<TemplateRun>(
    `SELECT ${columns} FROM template_runs WHERE template_id = $1 ORDER BY started_at DESC`,
    [templateId],
  );
  return result.rows;
}
