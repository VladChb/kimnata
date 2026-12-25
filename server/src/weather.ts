import { weatherRequestSchema, type Weather, type WeatherReply } from "@kimnata/shared/weather";
import { z } from "zod";
import { EventLimit } from "./drawing-board.ts";
import type { RelayServer } from "./relay.ts";

// Відповіді чужого сервісу перевіряємо так само, як дані з мережі.
// Тут z.object, а не strictObject: зайві поля сервісу нас не цікавлять.
const placesSchema = z.object({
  results: z.array(z.object({ name: z.string(), latitude: z.number(), longitude: z.number() })).optional(),
});
const forecastSchema = z.object({
  current: z.object({ temperature_2m: z.number(), weather_code: z.int() }),
  daily: z.object({
    temperature_2m_max: z.array(z.number()).min(1),
    temperature_2m_min: z.array(z.number()).min(1),
  }),
});

// Сервіс оновлює погоду раз на 15 хвилин, частіше питати немає сенсу.
const FRESH_MS = 15 * 60 * 1000;
const MAX_CITIES = 200;

export type LoadJson = (url: URL) => Promise<unknown>;

const loadJson: LoadJson = async (url) => {
  // Без інтернету не чекаємо довго.
  const reply = await fetch(url, { signal: AbortSignal.timeout(4000) });
  if (!reply.ok) throw new Error(`сервіс погоди відповів ${reply.status}`);
  return reply.json();
};

function link(address: string, params: Record<string, string>): URL {
  const url = new URL(address);
  for (const [name, value] of Object.entries(params)) url.searchParams.set(name, value);
  return url;
}

export type GetWeather = (city: string) => Promise<WeatherReply>;

// Погода з Open-Meteo. Назовні йде лише назва міста, ключ не потрібен.
export function createWeather(load: LoadJson = loadJson, now: () => number = Date.now): GetWeather {
  // Ключ: назва міста малими літерами.
  const saved = new Map<string, { weather: Omit<Weather, "ageMs">; updatedAt: number }>();

  async function request(city: string): Promise<Omit<Weather, "ageMs"> | undefined> {
    const places = placesSchema.parse(
      await load(
        link("https://geocoding-api.open-meteo.com/v1/search", { name: city, count: "1", language: "uk" }),
      ),
    );
    const place = places.results?.[0];
    if (!place) return undefined;
    const { current, daily } = forecastSchema.parse(
      await load(
        link("https://api.open-meteo.com/v1/forecast", {
          latitude: String(place.latitude),
          longitude: String(place.longitude),
          current: "temperature_2m,weather_code",
          daily: "temperature_2m_max,temperature_2m_min",
          timezone: "auto",
          forecast_days: "1",
        }),
      ),
    );
    return {
      city: place.name,
      temperature: Math.round(current.temperature_2m),
      min: Math.round(daily.temperature_2m_min[0]!),
      max: Math.round(daily.temperature_2m_max[0]!),
      code: current.weather_code,
    };
  }

  return async (city) => {
    const key = city.toLowerCase();
    const last = saved.get(key);
    const reply = (entry: NonNullable<typeof last>): WeatherReply => ({
      ok: true,
      weather: { ...entry.weather, ageMs: now() - entry.updatedAt },
    });
    if (last && now() - last.updatedAt < FRESH_MS) return reply(last);
    try {
      const weather = await request(city);
      if (!weather) return { ok: false, error: "city_not_found" };
      const entry = { weather, updatedAt: now() };
      // Map пам'ятає порядок додавання, тому перший ключ — найстаріше місто.
      saved.delete(key);
      if (saved.size >= MAX_CITIES) saved.delete(saved.keys().next().value!);
      saved.set(key, entry);
      return reply(entry);
    } catch (error) {
      console.warn("Погода недоступна:", error instanceof Error ? error.message : error);
      // Без інтернету краще показати останні дані та їхній вік.
      return last ? reply(last) : { ok: false, error: "weather_unavailable" };
    }
  };
}

// Погоду питає лише пристрій, який показує віджет.
export function registerWeather(io: RelayServer, getWeather: GetWeather): void {
  io.on("connection", (socket) => {
    if (socket.data.client.role !== "pc") return;
    const limit = new EventLimit(2);
    socket.on("weather:get", async (data: unknown, ack: unknown) => {
      if (typeof ack !== "function") return;
      const request = weatherRequestSchema.safeParse(data);
      const reply: WeatherReply = !limit.take()
        ? { ok: false, error: "too_many_events" }
        : !request.success
          ? { ok: false, error: "invalid_data" }
          : await getWeather(request.data.city);
      ack(reply);
    });
  });
}
