#!/bin/bash
# Standalone installation for a NEW wrapper. Never reuse an existing Wine prefix.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail() { printf 'Ошибка. %s\n' "$*" >&2; exit 1; }
[[ $EUID != 0 ]] || fail 'Запускайте без sudo.'
[[ $(uname -s) == Darwin && $(sysctl -n hw.optional.arm64) == 1 ]] || fail 'Нужен Mac с Apple Silicon.'
version=$(sw_vers -productVersion)
IFS=. read -r major minor _ <<< "$version"
(( major > 14 || (major == 14 && minor >= 6) )) || fail 'Требуется macOS 14.6 или новее.'
app="$HOME/Applications/Sikarugir/Mir Tankov.app"
cache="$HOME/Library/Caches/mir-tankov-macos"
engine=WS12WineSikarugir11.0_1.tar.xz
template=Template-1.0.31.tar.xz
installer=tanki_install_ru.exe
base=https://github.com/Sikarugir-App
case ${1:-install} in
  install|--prepare) ;;
  *) fail 'Запуск через bash install.sh или bash install.sh --prepare' ;;
esac
[[ ! -e "$app" && ! -L "$app" ]] || fail "Уже существует $app. Ничего не меняю. См. README."
if ! arch -x86_64 /usr/bin/true 2>/dev/null; then
  echo 'Нужна Rosetta 2. Ознакомьтесь с условиями Apple.'
  softwareupdate --install-rosetta </dev/tty
  arch -x86_64 /usr/bin/true || fail 'Rosetta недоступна.'
fi
mkdir -p "$cache" "$(dirname "$app")"
tmp=$(mktemp -d "$cache/setup.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
verify() {
  [[ -f "$1" && ! -L "$1" ]] && [[ $(shasum -a 256 < "$1" | cut -d' ' -f1) == "$2" ]]
}
fetch() {
  local dest="$tmp/$1" url="$2" digest="$3" candidate
  echo "Проверяю $1"
  for candidate in "$cache/$1" "$HOME/Library/Application Support/Sikarugir/Engines/$1"; do
    if verify "$candidate" "$digest"; then
      cp "$candidate" "$dest"
      break
    fi
  done
  if [[ ! -f "$dest" ]]; then
    curl -q --fail --location --proto '=https' --retry 2 --connect-timeout 20 --progress-bar "$url" -o "$dest"
  fi
  verify "$dest" "$digest" || fail "SHA-256 не совпадает для $1. Установка остановлена."
  if [[ ! -e "$cache/$1" && ! -L "$cache/$1" ]]; then
    cp -n "$dest" "$cache/$1"
  fi
}
fetch "$template" "$base/Template/releases/download/v1.0/$template" 39f8d3ee1bfbb6f106cddef7a6106159b49d4ac5427e7f138f1284e7091a81f5
fetch "$engine" "$base/Engines/releases/download/v1.0/$engine" 67e29fb3d74f363af39c69ba11f9b13a79812c5db07cf4748672658e4a200a0e
fetch "$installer" https://lds.lesta.ru/lgc/prod/lgc_26.02.00.1307_ru/tanki_install_ru.exe a923181415a12b512cb0253ed5e157433872ec6ebf06984341ca525988567ce6
echo 'Распаковываю Sikarugir и Wine…'
tar -xf "$tmp/$template" -C "$tmp"
tar -xf "$tmp/$engine" -C "$tmp"
bundle="$tmp/Template-1.0.31.app"
mv "$tmp/wswine.bundle" "$bundle/Contents/SharedSupport/wine"
info="$bundle/Contents/Info.plist"
target='/Program Files (x86)/Lesta/GameCenter/lgc.exe'
backup=$(mktemp -d "$HOME/Library/Application Support/mir-tankov-install.XXXXXXXX")
echo "Копии конфигурации в $backup"
cp "$info" "$backup/Info.plist"
plutil -replace CFBundleName -string 'Mir Tankov' "$info"
plutil -replace CFBundleIdentifier -string "com.sikarugir.MirTankov$(uuidgen)" "$info"
plutil -replace 'Program Name and Path' -string "$target" "$info"
plutil -replace WINEDEBUG -string '-all' "$info"
plutil -lint "$info"
# Reserve the final path exclusively. Sikarugir creates links at first boot.
mkdir "$app" || fail 'Путь уже занят.'
mv "$bundle/Contents" "$app/"
launcher="$app/Contents/MacOS/wineskinlauncher"
prefix="$app/Contents/SharedSupport/prefix"
echo 'Создаю новый префикс. Первый запуск может занять несколько минут.'
"$launcher" WSS-wineprefixcreate
reg="$prefix/user.reg"
[[ -f "$reg" && ! -L "$reg" && -d "$prefix/drive_c/windows" ]] || fail 'Не удалось создать префикс.'
cp "$reg" "$backup/user.reg"
profile='[Tanki.exe];d3d11.maxFeatureLevel=10_0;d3d11.preferredMaxFrameRate=60;dxgi.handleAltTab=True'
grep -q '^\[Environment\]' "$reg" || fail 'Нет секции Environment.'
if grep -qi '^"DXMT_CONFIG"=' "$reg"; then fail 'DXMT_CONFIG уже задан.'; fi
LC_ALL=C awk -v profile="$profile" '
  /^\[Environment\]/ { pending=1 }
  pending && /^$/ { print "\"DXMT_CONFIG\"=\"" profile "\""; pending=0; done_count++ }
  { print }
  END { if (done_count != 1) exit 1 }
' "$backup/user.reg" > "$prefix/.setup.reg"
cmp -s "$reg" "$backup/user.reg" || fail 'Реестр изменился во время настройки.'
mv "$prefix/.setup.reg" "$reg"
grep -Fqx "\"DXMT_CONFIG\"=\"$profile\"" "$reg" || fail 'Профиль не записан.'
if [[ ${1:-} == --prepare ]]; then
  echo 'Оболочка подготовлена. Lesta не запущена и не установлена.'
  exit 0
fi
echo 'Устанавливаю Lesta Game Center. Если откроется окно входа, можно начинать работу.'
echo "Для следующих запусков откройте $app"
# The wrapper can stay alive as long as the installer-launched Game Center.
"$launcher" WSS-installer "$tmp/$installer" /SP- /SILENT /NORESTART &
job=$!
started=0
while kill -0 "$job" 2>/dev/null; do
  if [[ -f "$prefix/drive_c$target" ]] && pgrep -if '[/\\]lgc\.exe([[:space:]]|$)' >/dev/null; then
    started=1
  fi
  sleep 2
done
wait "$job" || echo 'Проверьте результат установки Lesta.'
[[ -f "$prefix/drive_c$target" ]] || fail "Не найден lgc.exe. Откройте Configure.app и выберите $cache/$installer в Install Software."
if [[ $started == 0 ]] && ! pgrep -if '[/\\]lgc\.exe([[:space:]]|$)' >/dev/null; then
  open "$app"
fi
