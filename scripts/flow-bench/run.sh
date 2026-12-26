#!/usr/bin/env bash
# Перелив обводки подписки, пока она открывается или закрывается (main.swift), на Linux: сам
# App/Sources/Minimal/AccentFlow.swift и пружина списка из ServerList.swift, вместо UIKit — заглушка
# (UIKit.swift). Печатает только прогоны с ошибками и итог. Нужен swiftc (Swift 6, download.swift.org).
# Проверяет движение, а не вид: для него — запись в симуляторе, lab.yml с film = yes.
set -euo pipefail
cd "$(dirname "$0")"
APP=../../App/Sources/Minimal
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

swiftc -O -parse-as-library -emit-library -emit-module -module-name UIKit UIKit.swift -o "$OUT/libUIKit.so" -emit-module-path "$OUT/UIKit.swiftmodule"
# Всё, что в классе закрыто, проверке открыто; селекторов на Linux нет.
sed -E -e 's/@objc private func/func/' -e 's/CADisplayLink\(target: self, selector: #selector\(beat\(_:\)\)\)/CADisplayLink()/' \
  -e 's/private\(set\) //' -e 's/^( *)private /\1/' "$APP/AccentFlow.swift" > "$OUT/AccentFlow.swift"
{
  echo 'import UIKit'
  awk '/^struct DisclosureSpring/ { on = 1 } on { print } on && /^}/ { exit }' "$APP/ServerList.swift"
  echo 'enum Trial { static let closeSpring = CloseSpring.soft }'
  awk '/^    enum CloseSpring/ { on = 1 } on { print } on && /^    }/ { exit }' "$APP/TrialLayouts.swift"
} > "$OUT/Spring.swift"
cp main.swift "$OUT/main.swift"
swiftc -O -swift-version 5 "$OUT"/{AccentFlow,Spring,main}.swift -I "$OUT" -L "$OUT" -lUIKit -Xlinker -rpath -Xlinker "$OUT" -o "$OUT/flow"
parts=$(nproc)
for part in $(seq 0 $((parts - 1))); do "$OUT/flow" "$part" "$parts" > "$OUT/$part.txt" & done
wait
grep -hv ' runs, ' "$OUT"/*.txt || true
awk '/ runs, / { runs += $1; failed += $3 } END { print runs " runs, " failed " with faults"; exit failed || !runs }' "$OUT"/*.txt
