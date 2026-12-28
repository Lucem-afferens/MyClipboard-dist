#!/usr/bin/env bash
# Установка MyClipboard (macOS) с публичного канала релизов.
#
#   curl -fsSL https://raw.githubusercontent.com/Lucem-afferens/MyClipboard-dist/main/install.sh | bash
#
set -euo pipefail

REPO="${MYCLIPBOARD_DIST_REPO:-Lucem-afferens/MyClipboard-dist}"
API="https://api.github.com/repos/${REPO}/releases"
DEST="/Applications"
APP_NAME="MyClipboard.app"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/myclipboard-install.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║   MyClipboard — установка                ║"
echo "╚══════════════════════════════════════════╝"
echo ""

OS="$(uname -s 2>/dev/null || echo unknown)"
if [[ "$OS" != "Darwin" ]]; then
  echo "Эта команда для macOS."
  echo ""
  echo "На Windows откройте PowerShell и выполните:"
  echo "  irm https://raw.githubusercontent.com/${REPO}/main/install.ps1 | iex"
  echo ""
  echo "Инструкция: https://github.com/${REPO}/blob/main/INSTALL.md"
  exit 1
fi

if [[ ! -w "$DEST" ]]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
  echo "→ Установка в $DEST (нет прав на /Applications)"
else
  echo "→ Установка в $DEST"
fi

echo "→ Ищу сборку для macOS…"
CATALOG="$TMP/releases.json"
if ! curl --connect-timeout 10 --max-time 25 -fsL "${API}?per_page=20" -o "$CATALOG"; then
  echo "→ Проверяю публичный список сборок…"
  curl -fsSL "https://raw.githubusercontent.com/${REPO}/main/latest.json" -o "$CATALOG"
fi
RELEASE="$(
  python3 - "$CATALOG" "$REPO" <<'PYTHON'
import json, re, sys
with open(sys.argv[1]) as source:
    releases = json.load(source)
if isinstance(releases, dict):
    releases = [releases]
for release in releases:
    if release.get("draft") or release.get("prerelease"):
        continue
    tag = release.get("tag_name", "")
    if not re.fullmatch(r"v[0-9]+(?:[.][0-9]+){3}", tag):
        continue
    name = "MyClipboard-" + tag[1:].rsplit(".", 1)[0] + "-macOS.zip"
    url = f"https://github.com/{sys.argv[2]}/releases/download/{tag}/{name}"
    for asset in release.get("assets", []):
        if asset["name"] == name and asset["browser_download_url"] == url:
            print(url, asset.get("digest") or "missing")
            sys.exit(0)
PYTHON
)"
read -r ZIP_URL DIGEST <<< "$RELEASE" || true
if [[ -z "${ZIP_URL:-}" ]]; then
  echo ""
  echo "✗ Сборка для macOS пока недоступна."
  echo "  https://github.com/${REPO}/releases"
  exit 1
fi

ZIP_FILE="$TMP/MyClipboard-macOS.zip"
echo "→ Скачиваю…"
echo "  $ZIP_URL"
curl -fL --progress-bar -o "$ZIP_FILE" "$ZIP_URL"

if [[ "$DIGEST" != "sha256:$(shasum -a 256 "$ZIP_FILE" | cut -d' ' -f1)" ]]; then
  echo "Ошибка проверки SHA-256. Установка отменена." >&2
  exit 1
fi

echo "→ Распаковываю…"
ditto -x -k "$ZIP_FILE" "$TMP/extracted"

APP_SRC="$(find "$TMP/extracted" -name "$APP_NAME" -type d | head -n 1)"
if [[ -z "$APP_SRC" || ! -d "$APP_SRC" ]]; then
  echo "✗ В архиве не найден $APP_NAME" >&2
  exit 1
fi

codesign --verify --deep --strict "$APP_SRC"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_SRC/Contents/Info.plist")" == app.local.MyClipboard ]]
if [[ "${MYCLIPBOARD_VERIFY_ONLY:-0}" == 1 ]]; then
  echo "Архив и подпись приложения проверены."
  exit 0
fi
if pgrep -x "MyClipboard" >/dev/null 2>&1; then
  echo "→ Закрываю текущий MyClipboard…"
  osascript -e 'tell application "MyClipboard" to quit' >/dev/null 2>&1 || true
  for _ in {1..40}; do
    pgrep -x "MyClipboard" >/dev/null 2>&1 || break
    sleep 0.25
  done
  if pgrep -x "MyClipboard" >/dev/null 2>&1; then
    echo "Закройте MyClipboard и повторите установку." >&2
    exit 1
  fi
fi

TARGET="$DEST/$APP_NAME"
echo "→ Копирую в $TARGET"
if [[ -e "$TARGET" ]]; then mv "$TARGET" "$TMP/previous.app"; fi
if ! ditto "$APP_SRC" "$TARGET" || ! codesign --verify --deep --strict "$TARGET"; then
  if [[ -e "$TARGET" ]]; then mv "$TARGET" "$TMP/failed.app"; fi
  if [[ -e "$TMP/previous.app" ]]; then mv "$TMP/previous.app" "$TARGET"; fi
  echo "Ошибка установки. Предыдущая версия сохранена." >&2
  exit 1
fi

echo "→ Снимаю карантин macOS…"
xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true

echo "→ Запускаю…"
open "$TARGET" || true

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║   Готово                                 ║"
echo "╚══════════════════════════════════════════╝"
echo ""
echo "Что дальше:"
echo "  1. Menu Bar справа вверху — иконка MyClipboard (не в Dock; иногда за «›»)"
echo "  2. Системные настройки → Конфиденциальность → Универсальный доступ → вкл."
echo "  3. Скопируйте текст → ⌘⌥V → Enter"
echo ""
echo "Схема и подробности:"
echo "  https://github.com/${REPO}/blob/main/INSTALL.md"
echo "Обновления доступны в меню MyClipboard → Проверить обновления…"
echo ""
