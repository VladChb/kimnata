// Ключ учасника на цьому пристрої.
export interface SavedKey {
  code: string;
  name: string;
  key: string;
}

const ITEM = "participant";

function read(storage: Storage): SavedKey | null {
  try {
    const data: unknown = JSON.parse(storage.getItem(ITEM) ?? "null");
    if (typeof data !== "object" || data === null) return null;
    const { code, name, key } = data as Partial<SavedKey>;
    return code && name && key ? { code, name, key } : null;
  } catch {
    // Пошкоджений запис або браузер заборонив зберігання.
    return null;
  }
}

// sessionStorage окремий у кожній вкладці й переживає її перезавантаження,
// тому з одного комп'ютера можуть грати кілька учасників.
export const loadTabKey = () => read(sessionStorage);

// localStorage спільний для всіх вкладок. Він допоможе, якщо вкладку закрили.
export const loadDeviceKey = () => read(localStorage);

export function saveKey(saved: SavedKey): void {
  try {
    sessionStorage.setItem(ITEM, JSON.stringify(saved));
    localStorage.setItem(ITEM, JSON.stringify(saved));
  } catch {
    // Грати можна й так, лише перезавантаження сторінки вимагатиме нового входу.
  }
}

export function forgetKey(key: string): void {
  for (const storage of [sessionStorage, localStorage]) {
    // В іншій вкладці міг зайти інший учасник, його ключ не чіпаємо.
    if (read(storage)?.key === key) storage.removeItem(ITEM);
  }
}
