import pg from "pg";

// Pool тримає кілька готових з'єднань із базою, як пул у ADO.NET.
export function createPool(connectionString: string | undefined): pg.Pool {
  if (!connectionString) {
    throw new Error("Немає DATABASE_URL. Створіть .env за зразком .env.example");
  }
  const pool = new pg.Pool({ connectionString, connectionTimeoutMillis: 5000 });
  // Без цього обробника розрив з'єднання з базою зупинив би весь сервер.
  pool.on("error", (error) => console.error("З'єднання з базою втрачено:", error.message));
  return pool;
}

// Виконує кілька запитів як одне ціле: або зберігаються всі зміни, або жодна.
// Те саме, що SqlTransaction у C#.
export async function withTransaction<T>(
  db: pg.Pool,
  work: (client: pg.PoolClient) => Promise<T>,
): Promise<T> {
  const client = await db.connect();
  try {
    await client.query("BEGIN");
    const result = await work(client);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}
