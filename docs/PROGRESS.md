# Стан проєкту

**Поточний етап:** 1. Основа. План очікує підтвердження власника, код етапу 1 ще не почато. Етап 0 завершено 18.12.2026, Flutter лишаємо.

## Зроблено

- Сервер прототипу: `docs/PROTOCOL.md`, `shared/`, `server/`. 7 автотестів.
- Застосунок `app/`: ролі «Пульт» і «Цей ПК», дії `open_url` і `slides`. 12 автотестів.
- Windows і Android: власник проєкту підтвердив, що кнопка відкриває сайт і гортає слайди в PowerPoint (18.12.2026).
- Linux: написано `LinuxSystemController` і тести з імітацією запуску програм.
- Ubuntu 24.04.3 (18.12.2026): проєкт скопійовано в `~/kimnata`. Node 24.24.0 у `~/.local/opt`, Flutter 3.50.3 у `~/flutter`, обидва з офіційних архівів із перевіркою SHA-256. `npm test` 7/7, `npm run typecheck` без помилок, `flutter analyze` без зауважень, `flutter test` 12/12, `flutter build linux` зібрано. Wayland: власник перевірив з телефона, сайт відкривається, замість гортання з'являється повідомлення (18.12.2026). X11 («Ubuntu on Xorg»): власник перевірив з телефона, слайди в LibreOffice Impress гортаються вперед і назад (18.12.2026).

## Середовище в Ubuntu

Перед командами: `export PATH=$HOME/.local/opt/node-v24.24.0-linux-x64/bin:$HOME/flutter/bin:$PATH`. Системні пакети: `clang cmake ninja-build libgtk-3-dev xdotool` (перед встановленням потрібен `sudo apt update`, інакше apt дає 404).

## Середовище у Windows

Node.js 24, Flutter 3.50.3 у `D:\flutter`, Visual Studio Community 2026 Insiders з C++, Android SDK з NDK 28.2.13676358, JDK 21.

## Команди

З кореня проєкту: `npm run dev` запускає сервер, `npm test` тести сервера, `npm run typecheck` перевірку типів.

З папки `app/`: `flutter test`, `flutter analyze`, `flutter build windows`, `flutter build linux`, `flutter build apk --debug`. У Windows замість `flutter` пишемо `D:\flutter\bin\flutter.bat`.

## Наступний крок

Погодити план етапу 1: Docker Compose, база, міграції, вхід, підключення пристрою, статус.

## Відомі проблеми

- Нові версії Ubuntu можуть не мати сеансу X11. Тоді поставити поруч Xfce: `sudo apt install xfce4` і вибрати його на екрані входу.
- `flutter create --platforms=...` створює зайвий `app/test/widget_test.dart`, його треба видаляти.
- Новий `sdkmanager` ділить назви на зразок `ndk;28.2.13676358` по крапці з комою, тому Gradle не встановлює NDK сам. На іншому ПК: `android.exe sdk install ndk/28.2.13676358` з папки `cmdline-tools/latest/bin`.
- Мало місця: близько 20 ГБ вільно на кожному з дисків C: і D:.
- Домашня мережа у Windows «Приватна», а правило брандмауера для Node.js є лише для «Публічної». Якщо телефон не підключається, додати дозвіл для «Приватної».
- Сервер прототипу не має входу й слухає всі мережі, зокрема Radmin VPN. Під час перевірок VPN вимикати.
- `SPEC.md` у корені є копією `docs/SPEC.md`. Запропоновано прибрати, рішення ще немає.
- Перезапуск сервера під час роботи перевірено автотестом, на справжніх пристроях ще ні.

## Потім

Ідеї поза поточним обсягом.
