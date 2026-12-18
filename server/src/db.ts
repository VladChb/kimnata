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
