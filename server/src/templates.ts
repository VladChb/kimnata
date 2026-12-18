import {
  scheduleSchema,
  templateParamsSchema,
  templateSchema,
  type Template,
  type TemplateInput,
  type TemplateRun,
} from "@kimnata/shared/templates";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { findUser } from "./auth.ts";
import { withTransaction } from "./db.ts";
import { fail } from "./http.ts";
import { listRuns } from "./template-runs.ts";

// 50 дій із довгими адресами сайтів не вміщаються в загальну межу 10 КБ.
const bodyLimit = 200_000;

// Повертає шаблони власника або один із них, якщо вказано templateId.
export async function listTemplates(
  db: pg.Pool | pg.PoolClient,
  userId: string,
  templateId?: string,
): Promise<Template[]> {
  // json_agg збирає рядки дій у масив, а «||» додає тип до параметрів.
  // FILTER потрібен для шаблону без дій: їх могло не лишитися після видалення пристрою.
  const result = await db.query<Template>(
    `SELECT t.id, t.name, t.offline_policy AS "offlinePolicy", t.scene,
       (
         SELECT json_build_object('days', s.days, 'time', s.time, 'enabled', s.enabled)
         FROM template_schedules s WHERE s.template_id = t.id
       ) AS schedule,
       COALESCE(
         json_agg(
           json_build_object(
             'deviceId', a.device_id,
             'delaySeconds', a.delay_seconds,
             'action', jsonb_build_object('type', a.type) || a.params
           ) ORDER BY a.position
         ) FILTER (WHERE a.template_id IS NOT NULL),
         '[]'
       ) AS actions
     FROM templates t
     LEFT JOIN template_actions a ON a.template_id = t.id
     WHERE t.user_id = $1 AND ($2::uuid IS NULL OR t.id = $2)
     GROUP BY t.id
     ORDER BY t.created_at, t.id`,
    [userId, templateId ?? null],
  );
  return result.rows;
}

// Чи всі пристрої належать власнику. FOR KEY SHARE не дає видалити їх,
// доки не завершиться транзакція.
async function ownsDevices(db: pg.PoolClient, userId: string, input: TemplateInput): Promise<boolean> {
  const ids = new Set(input.actions.map((item) => item.deviceId.toLowerCase()));
  const result = await db.query(
    "SELECT id FROM devices WHERE user_id = $1 AND id = ANY($2::uuid[]) FOR KEY SHARE",
    [userId, [...ids]],
  );
  return result.rowCount === ids.size;
}

async function insertActions(db: pg.PoolClient, templateId: string, input: TemplateInput): Promise<void> {
  for (const [position, { deviceId, delaySeconds, action }] of input.actions.entries()) {
    const { type, ...params } = action;
    await db.query(
      `INSERT INTO template_actions (template_id, position, device_id, delay_seconds, type, params)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [templateId, position, deviceId, delaySeconds, type, params],
    );
  }
}

// Частина TemplateRunner, потрібна цим запитам.
interface Runs {
  findActive(templateId: string): TemplateRun | undefined;
  templateRemoved(templateId: string): void;
}

export function registerTemplates(app: FastifyInstance, db: pg.Pool, runs: Runs): void {
  app.get("/templates", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    return { templates: await listTemplates(db, user.id) };
  });

  app.post("/templates", { bodyLimit }, async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const body = templateSchema.safeParse(request.body);
    if (!body.success) return fail(reply, 400, "invalid_data");

    const template = await withTransaction(db, async (client) => {
      if (!(await ownsDevices(client, user.id, body.data))) return undefined;
      const result = await client.query<{ id: string }>(
        "INSERT INTO templates (user_id, name, offline_policy, scene) VALUES ($1, $2, $3, $4) RETURNING id",
        [user.id, body.data.name, body.data.offlinePolicy, body.data.scene],
      );
      const id = result.rows[0]!.id;
      await insertActions(client, id, body.data);
      return (await listTemplates(client, user.id, id))[0];
    });
    if (!template) return fail(reply, 404, "device_not_found");
    return reply.code(201).send(template);
  });

  // Замінює шаблон повністю. Транзакція не дає зберегти його наполовину.
  app.put("/templates/:id", { bodyLimit }, async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = templateParamsSchema.safeParse(request.params);
    const body = templateSchema.safeParse(request.body);
    if (!params.success || !body.success) return fail(reply, 400, "invalid_data");

    const { id } = params.data;
    const result = await withTransaction(db, async (client) => {
      if (!(await ownsDevices(client, user.id, body.data))) return "device_not_found";
      const updated = await client.query(
        "UPDATE templates SET name = $1, offline_policy = $2, scene = $3 WHERE id = $4 AND user_id = $5",
        [body.data.name, body.data.offlinePolicy, body.data.scene, id, user.id],
      );
      if (updated.rowCount === 0) return "template_not_found";
      await client.query("DELETE FROM template_actions WHERE template_id = $1", [id]);
      await insertActions(client, id, body.data);
      return (await listTemplates(client, user.id, id))[0]!;
    });
    return typeof result === "string" ? fail(reply, 404, result) : result;
  });

  app.delete("/templates/:id", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = templateParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");

    const result = await db.query("DELETE FROM templates WHERE id = $1 AND user_id = $2", [
      params.data.id,
      user.id,
    ]);
    if (result.rowCount === 0) return fail(reply, 404, "template_not_found");
    runs.templateRemoved(params.data.id);
    return reply.code(204).send();
  });

  app.put("/templates/:id/schedule", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = templateParamsSchema.safeParse(request.params);
    const body = scheduleSchema.safeParse(request.body);
    if (!params.success || !body.success) return fail(reply, 400, "invalid_data");

    const { days, time, enabled } = body.data;
    const result = await db.query(
      `INSERT INTO template_schedules (template_id, days, time, enabled)
       SELECT id, $3, $4, $5 FROM templates WHERE id = $1 AND user_id = $2
       ON CONFLICT (template_id) DO UPDATE SET days = $3, time = $4, enabled = $5`,
      [params.data.id, user.id, days, time, enabled],
    );
    if (result.rowCount === 0) return fail(reply, 404, "template_not_found");
    return body.data;
  });

  app.get("/templates/:id/runs", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = templateParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");
    const [template] = await listTemplates(db, user.id, params.data.id);
    if (!template) return fail(reply, 404, "template_not_found");

    const saved = await listRuns(db, template.id);
    const active = runs.findActive(template.id);
    return {
      runs: saved.map((run): TemplateRun => {
        if (run.state !== "running") return run;
        // Запис «триває», якого немає в пам'яті, лишився після аварійної зупинки сервера.
        return active?.id === run.id ? active : { ...run, state: "interrupted" };
      }),
    };
  });

  app.post("/templates/:id/copy", async (request, reply) => {
    const user = await findUser(db, request);
    if (!user) return fail(reply, 401, "unauthorized");
    const params = templateParamsSchema.safeParse(request.params);
    if (!params.success) return fail(reply, 400, "invalid_data");

    const template = await withTransaction(db, async (client) => {
      // Розклад не копіюємо, щоб копія не запускалася сама.
      // 42 символи назви разом із « (копія)» дають найбільшу довжину 50.
      const result = await client.query<{ id: string }>(
        `INSERT INTO templates (user_id, name, offline_policy, scene)
         SELECT user_id, left(name, 42) || ' (копія)', offline_policy, scene
         FROM templates WHERE id = $1 AND user_id = $2 RETURNING id`,
        [params.data.id, user.id],
      );
      const copy = result.rows[0];
      if (!copy) return undefined;
      await client.query(
        `INSERT INTO template_actions (template_id, position, device_id, delay_seconds, type, params)
         SELECT $1, position, device_id, delay_seconds, type, params
         FROM template_actions WHERE template_id = $2`,
        [copy.id, params.data.id],
      );
      return (await listTemplates(client, user.id, copy.id))[0];
    });
    if (!template) return fail(reply, 404, "template_not_found");
    return reply.code(201).send(template);
  });
}
