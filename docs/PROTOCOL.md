# Протокол подій Socket.IO

Описано лише події етапу 0 (прототип). Схеми в коді: `shared/src/protocol.ts`.

## Ролі у прототипі

- `controller`: пульт, надсилає команди.
- `pc`: комп'ютер, виконує команди.

Входу ще немає, тому прототип запускаємо лише в домашній мережі.

## Події

| Подія | Напрямок | Дані | Відповідь (ack) |
|---|---|---|---|
| `device:hello` | клієнт → сервер | `{ role, name }` | `{ ok: true, deviceId }` або помилка |
| `device:status` | сервер → пульти | `{ devices: [{ deviceId, name }] }`, ПК онлайн | немає |
| `command:execute` | пульт → сервер | `{ commandId, deviceId, action }` | `{ ok: true }` або помилка |
| `command:execute` | сервер → ПК | `{ commandId, action }` | немає |
| `command:result` | ПК → сервер | `{ commandId, ok, error? }` | `{ ok: true }` або помилка |
| `command:result` | сервер → пульт | `{ commandId, ok, error? }` | немає |

Відповідь `{ ok: true }` на `command:execute` означає лише, що сервер передав команду.
Чи виконав її ПК, повідомляє `command:result`.

`commandId` має формат UUID. `deviceId` у прототипі діє до розриву з'єднання.

## Дії

| `type` | Поля |
|---|---|
| `open_url` | `url`, лише `http` або `https`, до 2048 символів |
| `slides` | `direction`: `next` або `previous` |

Інші типи та зайві поля сервер відхиляє. ПК перевіряє команду ще раз.

## Помилки

Формат: `{ ok: false, error }`.

| Код | Значення |
|---|---|
| `invalid_data` | Дані не відповідають схемі |
| `already_registered` | Повторний `device:hello` в одному з'єднанні |
| `forbidden` | Роль не має права на подію |
| `device_offline` | ПК не підключений |
| `duplicate_command` | Команда з таким `commandId` ще виконується |
| `unknown_command` | Сервер не чекає результату цієї команди від цього ПК |
| `timeout` | ПК не відповів за 5 секунд, надходить у `command:result` |

## Відкладено до етапу 2

Строк дії команди та захист від повторного виконання на самому ПК.

# HTTP-запити входу (етап 1)

Схеми в коді: `shared/src/auth.ts`. Дані передаються у форматі JSON.

| Запит | Дані | Успішна відповідь |
|---|---|---|
| `POST /auth/register` | `{ email, password }` | `201 { token, user: { id, email } }` |
| `POST /auth/login` | `{ email, password }` | `200 { token, user: { id, email } }` |
| `GET /auth/me` | токен | `200 { user: { id, email } }` |
| `POST /auth/logout` | токен | `204` без вмісту |

Токен передається в заголовку `Authorization: Bearer <token>` і діє 30 днів.
Пароль має від 8 до 128 символів. Пошта зберігається малими літерами.

Помилка має вигляд `{ error }`:

| Код | HTTP | Значення |
|---|---|---|
| `invalid_data` | 4xx | Дані не відповідають схемі |
| `invalid_credentials` | 401 | Неправильна пошта або пароль, без уточнення |
| `unauthorized` | 401 | Немає токена або він не діє |
| `email_taken` | 409 | Пошту вже зареєстровано |
| `too_many_attempts` | 429 | Понад 10 спроб за хвилину з однієї адреси |
| `internal_error` | 500 | Помилка сервера, подробиці лише в його журналі |
