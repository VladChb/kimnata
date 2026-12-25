import { z } from "zod";

export const citySchema = z
  .string()
  .trim()
  .min(1)
  .max(60)
  .refine((city) => !/\p{Cc}/u.test(city));

// Пристрій, який показує віджет «Погода», питає її в сервера подією weather:get.
export const weatherRequestSchema = z.strictObject({ city: citySchema });

export interface Weather {
  // Назва, яку знайшов сервіс погоди.
  city: string;
  temperature: number;
  min: number;
  max: number;
  // Код погоди за таблицею WMO: 0 — ясно, 61 — дощ тощо.
  code: number;
  // Скільки часу минуло від оновлення. Не час: годинники пристроїв різні.
  ageMs: number;
}

export type WeatherError =
  | "invalid_data"
  | "too_many_events"
  | "city_not_found"
  | "weather_unavailable"; // немає інтернету, і старих даних теж немає

export type WeatherReply = { ok: true; weather: Weather } | { ok: false; error: WeatherError };
