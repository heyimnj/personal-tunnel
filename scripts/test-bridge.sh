#!/usr/bin/env bash
# Тесты моста core/bridge на текущей системе (Linux в CI): ядро sing-box без туннеля
# измеряет серверы, Xray-core подключён без конфликтов с sing-box.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/core-env.sh
source "$ROOT/scripts/core-env.sh"
fetch_core
fetch_xray
# Personal Tunnel's own patches to the core carry their tests (core/patches):
# the certificate pin (PT-03) in both TLS engines.
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'CertificateSHA256' ./common/tls/)
# The DNS group's `ordered` mode (0006): HTTPS first, plain DNS while it fails.
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'Ordered' ./dns/transport/group/)
# The service's traffic read in process (0008), for the extension's session history.
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'TrafficTotalWithoutServiceLX' ./experimental/libbox/)
# Closed connections no longer listed are kept by route and site, and a core started again
# in the same session goes on with them (0009). Every saved log line carries its time (0014).
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" ./common/trafficcontrol/)
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'TrafficCarriedAcrossReloadLX|SavedLinesCarryTheirTimeLX' ./daemon/)
# A query in a WebSocket/HTTP path reaches the server as the query (0007).
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'PathQueryLX' ./transport/v2raywebsocket/)
# The rule sets' lists in a file mapping instead of Go's heap answer as before (0012).
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" ./common/srs/)
# A UDP socket's packets go each their own way: a call that began with a private or a
# Russian address no longer leaves past the VPN whole, and one that began with an address
# servers refuse is not swallowed whole by the server (0013; scripts/e2e-calls.py).
# A closed gVisor stack lets go of the core it was started for: a reload in place no
# longer leaves one more whole core in memory (0016).
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'AddressKindLX|SessionLimitThroughVPNLX' ./route/)
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'LimitedDestinationsLX|GVisorCloseEndsItsQueueLX' github.com/sagernet/sing-tun)
# A web page's QUIC connection begun before a reload in place is refused after it, as TCP's
# are: a site no longer goes on with the address it saw first (0017; scripts/e2e-switch.py).
(cd "$CORE_CHECKOUT" && go test -count=1 -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" -run 'QUIC.*LX' ./protocol/tun/)
cd "$BRIDGE_DIR"
go vet -tags "$CHECK_TAGS" ./...
# Конфигурации проверки серверов из tunnelcore-fixtures, если они уже записаны.
if [ -d "$ROOT/build/fixtures" ]; then export PT_PROBE_FIXTURES="$ROOT/build/fixtures"; fi
go test -trimpath -tags "$CHECK_TAGS" -ldflags "-checklinkname=0" ./...
