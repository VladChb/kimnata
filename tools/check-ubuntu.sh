#!/usr/bin/env bash
# Перевіряє, чи готова Ubuntu до етапу 0. Нічого не встановлює й не змінює.

missing=0

check() { # назва, команда, підказка
  if command -v "$2" >/dev/null 2>&1; then
    echo "[є]    $1"
  else
    echo "[НЕМА] $1: $3"
    missing=$((missing + 1))
  fi
}

echo "Система: $(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME")"
echo "Вільно в домашній папці: $(df -h "$HOME" | awk 'NR==2 {print $4}')"

if [ "$XDG_SESSION_TYPE" = "x11" ]; then
  echo "[є]    Сеанс X11"
else
  echo "[НЕМА] Сеанс X11 (зараз: ${XDG_SESSION_TYPE:-невідомо})"
  echo "       На екрані входу виберіть «Ubuntu on Xorg»."
  echo "       Якщо пункту немає: sudo apt install xfce4, потім виберіть «Xfce»."
  missing=$((missing + 1))
fi

node_major=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
if [ "$node_major" -ge 24 ]; then
  echo "[є]    Node.js $(node -v)"
else
  echo "[НЕМА] Node.js 24 або новіший (зараз: $(node -v 2>/dev/null || echo немає))"
  missing=$((missing + 1))
fi

check "Flutter" flutter "встановити ту саму версію, що й у Windows (docs/PROGRESS.md)"
check "Git" git "sudo apt install git"
check "xdotool" xdotool "sudo apt install xdotool"
check "playerctl" playerctl "sudo apt install playerctl"
check "wpctl" wpctl "sudo apt install wireplumber"
check "xdg-open" xdg-open "sudo apt install xdg-utils"
check "LibreOffice" libreoffice "sudo apt install libreoffice-impress"
check "clang" clang++ "sudo apt install clang"
check "cmake" cmake "sudo apt install cmake"
check "ninja" ninja "sudo apt install ninja-build"
check "pkg-config" pkg-config "sudo apt install pkg-config"

if pkg-config --exists gtk+-3.0 2>/dev/null; then
  echo "[є]    GTK 3 для збірки"
else
  echo "[НЕМА] GTK 3 для збірки: sudo apt install libgtk-3-dev"
  missing=$((missing + 1))
fi

if pkg-config --exists libsecret-1 2>/dev/null; then
  echo "[є]    libsecret для збереження входу"
else
  echo "[НЕМА] libsecret: sudo apt install libsecret-1-dev"
  missing=$((missing + 1))
fi

echo
if [ "$missing" -eq 0 ]; then
  echo "Усе готово."
else
  echo "Бракує: $missing. Підказки вище."
  exit 1
fi
