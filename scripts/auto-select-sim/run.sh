#!/bin/bash
# Автовыбор без iPhone: настоящие AutoSelect.swift и ConnectionHealth.swift приложения против придуманной сети
# (Fakes.swift) в 18 случаях сразу (main.swift): сервер замолчал, нет интернета, сеть то есть, то нет, и так далее.
# Около 3,5 минуты; нужен Swift для Linux в PATH.
#   scripts/auto-select-sim/run.sh [случай…]
# TC_BUILD — папка готовой сборки TunnelCore (`swift build --scratch-path`), чтобы не собирать заново.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); work=$root/build/auto-select-sim
core=${TC_BUILD:-$work/core}
swift build --package-path "$root/Packages/TunnelCore" --scratch-path "$core" --product TunnelCore 2>&1 | tail -1
rm -rf "$work/src" "$work/out"; mkdir -p "$work/src" "$work/out"
for f in AutoSelect ConnectionHealth Observable; do grep -v '^import UIKit$' "$root/App/Sources/Core/$f.swift" > "$work/src/$f.swift"; done
# Проверки сервера раз в 4 секунды вместо 45, чтобы не ждать. Таймер Foundation на Linux срабатывает сразу, а не через
# указанное время, как на iOS.
sed -i -e 's/private static let interval: TimeInterval = 45$/private static let interval: TimeInterval = 4/' \
  -e 's/Timer(timeInterval: delay, repeats: false)/Timer(fire: Date().addingTimeInterval(delay), interval: 0, repeats: false)/' "$work/src/ConnectionHealth.swift"
grep -q 'interval: TimeInterval = 4$' "$work/src/ConnectionHealth.swift" && grep -q 'Timer(fire' "$work/src/ConnectionHealth.swift" || { echo "ConnectionHealth.swift изменился: поправьте sed здесь"; exit 1; }
cp "$here"/*.swift "$work/src/"
# Только то, что есть в исходниках сейчас: в папке сборки остаются и объекты удалённых файлов.
objects=()
while read -r f; do o="$core/debug/TunnelCore.build/$f.o"; if [ -f "$o" ]; then objects+=("$o"); fi; done < <(find "$root/Packages/TunnelCore/Sources/TunnelCore" -name '*.swift' -printf '%f\n')
(cd "$work/src" && swiftc -swift-version 5 -suppress-warnings -I "$core/debug/Modules" ./*.swift "${objects[@]}" -o "$work/sim")
scenes=("$@")
[ ${#scenes[@]} -gt 0 ] || read -r -a scenes <<< "$(grep -o '^case "[^:]*' "$here/main.swift" | grep -o '"[^"]*"' | tr -d '"' | tr '\n' ' ')"
for s in "${scenes[@]}"; do "$work/sim" "$s" > "$work/out/$s.txt" 2>&1 & done; wait
grep -h '^RESULT\|rror' "$work"/out/*.txt; echo "Ход каждого случая: $work/out"
[ "$(grep -hc '^RESULT .*: ok' "$work"/out/*.txt | paste -sd+ | bc)" -eq ${#scenes[@]} ]
