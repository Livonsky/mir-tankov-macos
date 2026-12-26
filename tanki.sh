#!/bin/bash
# macOS ships Bash 3.2. No external runtime required.
set -euo pipefail
umask 077
die() { printf 'Ошибка. %s\n' "$*" >&2; exit 1; }
usage() {
  echo 'bash tanki.sh install | {check|apply|play|undo} [путь к .app] [папка игры внутри drive_c]'
}
mode=${1:-check}
case "$mode" in
  install)
    [[ $# == 1 ]] || die 'Для install не нужны пути.'
    if [[ -d '/Applications/Sikarugir Creator.app' ]]; then
      echo 'Sikarugir Creator уже установлен.'
      exit 0
    fi
    command -v brew >/dev/null || die 'Установите Homebrew с https://brew.sh/'
    brew trust Sikarugir-App/sikarugir
    brew install --cask Sikarugir-App/sikarugir/sikarugir
    exit 0 ;;
  check|apply|play|undo) ;;
  -h|--help) usage; exit 0 ;;
  *) usage; exit 2 ;;
esac
[[ $# -le 3 ]] || die 'Слишком много аргументов.'
app=${2:-"$HOME/Applications/Sikarugir/Mir Tankov.app"}
rel=${3:-Games/Tanki}
[[ "$rel" != /* && "/$rel/" != */../* ]] || die 'Укажите путь относительно drive_c.'
app=$(cd -P -- "$app" && pwd -P) || die 'Оболочка не найдена. Укажите полный путь к .app.'
support="$app/Contents/SharedSupport"
info="$app/Contents/Info.plist"
drive=$(cd -P -- "$support/prefix/drive_c" && pwd -P) || die 'Нет drive_c.'
game=$(cd -P -- "$drive/$rel" && pwd -P) || die 'Проверьте путь установки игры в Lesta.'
[[ "$drive" == "$app/"* && "$game" == "$drive/"* && ! -L "$game/win64" ]] || die 'Папка вне оболочки или win64 является ссылкой.'
[[ -f "$game/win64/Tanki.exe" && -f "$info" ]] || die 'Не найден клиент win64/Tanki.exe или Info.plist.'
read_key() { /usr/bin/plutil -extract "$1" raw "$info" 2>/dev/null || echo '?'; }
profile() {
  printf '%s\n' 'd3d11.maxFeatureLevel = 10_0' 'd3d11.preferredMaxFrameRate = 60' 'dxgi.handleAltTab = True'
}
files=("$game/dxmt.conf" "$game/win64/dxmt.conf")
id=$(printf '%s' "$game" | /usr/bin/shasum -a 256 | cut -d' ' -f1)
state="$HOME/Library/Application Support/mir-tankov-macos/$id"
matches() { profile | cmp -s - "$1"; }
if [[ "$mode" != undo ]]; then
  engine=$(cat "$support/wine/version" 2>/dev/null || echo '?')
  template=$(read_key CFBundleVersion)
  echo "Sikarugir $template • $engine • MSync $(read_key WINEMSYNC)"
  echo "Игра в $game"
  [[ "$template" == 1.0.31 && "$engine" == 'wine sikarugir 11.0 (revision 1)' ]] ||
    echo 'Внимание! Версии отличаются от проверенных.'
  [[ $(read_key DXVK) == 0 && $(read_key D3DMETAL) == 0 ]] ||
    die 'В Configure отключите DXVK и D3DMetal для использования DXMT.'
  if [[ "$mode" == play ]]; then
    target=$(read_key 'Program Name and Path')
    [[ "$target" == */lgc.exe && -f "$drive/$target" ]] || die 'Укажите lgc.exe в Configure.'
    exec /usr/bin/open "$app"
  fi
fi
if [[ "$mode" != check ]]; then
  processes=$(/bin/ps -Ao comm=)
  if grep -Eiq '(^|[/\\])(Tanki|lgc|lesta_gc)\.exe$|wineserver' <<< "$processes"; then
    die 'Закройте игру, Lesta и Wine перед изменениями.'
  fi
fi
# Check both files before writing anything. Never adopt pre-existing files.
for i in 0 1; do
  f=${files[$i]}
  [[ ! -L "$f" ]] || die "Ссылка вместо файла $f"
  if [[ -e "$f" ]]; then
    [[ -f "$f" ]] || die "Ожидался файл $f"
    if matches "$f"; then
      echo "Профиль совпадает • $f"
    elif [[ "$mode" == undo && ! -f "$state/$i" ]]; then
      echo "Сторонний файл пропущен • $f"
    else
      die "Собственные настройки в $f сохранены. Сравните их с README."
    fi
  else
    echo "Нет профиля • $f"
  fi
done
[[ "$mode" != check ]] || exit 0
mkdir -p "$state"
lock="$state/lock"
mkdir "$lock" || die "Проверьте, нет ли другого запуска. Блокировка $lock"
trap 'rmdir "$lock"' EXIT
if [[ "$mode" == undo ]]; then
  backup=$(mktemp -d "$state/backup.XXXXXX")
  echo "Копии перед откатом в $backup"
fi
for i in 0 1; do
  f=${files[$i]}
  marker="$state/$i"
  if [[ "$mode" == apply ]]; then
    [[ ! -e "$f" ]] || continue
    (set -C; profile > "$f")
    matches "$f" || die "Не удалось проверить $f"
    printf '%s\n' "$f" > "$marker"
    echo "Создан $f"
  elif [[ -f "$marker" ]]; then
    [[ $(cat "$marker") == "$f" ]] || die 'Путь изменился.'
    if [[ -e "$f" ]]; then
      matches "$f" || die "Файл изменился $f"
      cp -p "$f" "$backup/$i.conf"
      cmp -s "$f" "$backup/$i.conf" || die 'Ошибка резервного копирования.'
      rm "$f"
      echo "Удалён $f"
    fi
    rm "$marker"
  fi
done
echo 'Готово.'
