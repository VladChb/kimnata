import assert from "node:assert/strict";
import { beforeEach, describe, test } from "node:test";
import { createWeather } from "../src/weather.ts";

const place = { results: [{ name: "Львів", latitude: 49.8, longitude: 24, country: "Україна" }] };
const forecast = {
  current: { temperature_2m: 2.5, weather_code: 61 },
  daily: { temperature_2m_max: [4.2], temperature_2m_min: [-1.4] },
};

describe("погода", () => {
  let now: number;
  let urls: URL[];
  let answer: (url: URL) => unknown;

  beforeEach(() => {
    now = 0;
    urls = [];
    answer = (url) => (url.host.startsWith("geocoding") ? place : forecast);
  });

  const create = () =>
    createWeather(async (url) => {
      urls.push(url);
      return answer(url);
    }, () => now);

  test("назовні йде лише місто, а повторний запит бере збережене", async () => {
    const get = create();
    const weather = { city: "Львів", temperature: 3, min: -1, max: 4, code: 61 };
    assert.deepEqual(await get("львів"), { ok: true, weather: { ...weather, ageMs: 0 } });
    assert.deepEqual([...urls[0]!.searchParams.keys()], ["name", "count", "language"]);
    now = 60_000;
    assert.deepEqual(await get("Львів"), { ok: true, weather: { ...weather, ageMs: 60_000 } });
    assert.equal(urls.length, 2);
    now = 20 * 60_000;
    await get("Львів");
    assert.equal(urls.length, 4);
  });

  test("без інтернету показуємо останні дані та їхній вік", async () => {
    const get = create();
    await get("Львів");
    now = 3_600_000;
    answer = () => {
      throw new Error("немає мережі");
    };
    const reply = await get("Львів");
    assert.ok(reply.ok);
    assert.equal(reply.weather.ageMs, 3_600_000);
    assert.deepEqual(await get("Київ"), { ok: false, error: "weather_unavailable" });
  });

  test("невідоме місто й незрозуміла відповідь сервісу", async () => {
    const get = create();
    answer = () => ({});
    assert.deepEqual(await get("ййй"), { ok: false, error: "city_not_found" });
    answer = (url) => (url.host.startsWith("geocoding") ? place : { current: "тепло" });
    assert.deepEqual(await get("Львів"), { ok: false, error: "weather_unavailable" });
  });

  test("назва міста не може змінити адресу запиту", async () => {
    await create()("Львів&count=99#/../");
    assert.equal(urls[0]!.host, "geocoding-api.open-meteo.com");
    assert.equal(urls[0]!.searchParams.get("count"), "1");
  });
});
