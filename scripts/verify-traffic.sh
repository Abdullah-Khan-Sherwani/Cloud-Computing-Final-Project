#!/usr/bin/env bash
# Task 11 proof runner. Runs allowed and denied traffic checks and prints a UTC-stamped pass/fail table.
#
#   verify-traffic.sh --mode external --ingress-ip <pip-afw-ingress> [--partner-expect 200|BLOCKED]
#   verify-traffic.sh --mode app                 # run ON vm-app-01
#   verify-traffic.sh --mode vault               # run ON vm-data-01
#   verify-traffic.sh --mode attack --confirm-armed   # run ON vm-app-01, only while SOAR is armed
#
# Exit code: 0 when every check matches its expectation, 1 otherwise, 2 on bad usage.
# The 429 burst uses hey when installed, otherwise a Python thread pool (no extra install needed).
set -uo pipefail

APP_IP=10.11.1.4
DATA_IP=10.11.2.4

usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; }

MODE=""
INGRESS_IP="${BLOGBERT_INGRESS_IP:-}"
PARTNER_EXPECT=200
CONFIRM_ARMED=0
while [ $# -gt 0 ]; do
  case "$1" in
    --mode)           MODE="${2:-}"; shift 2 ;;
    --ingress-ip)     INGRESS_IP="${2:-}"; shift 2 ;;
    --partner-expect) PARTNER_EXPECT="${2:-}"; shift 2 ;;
    --confirm-armed)  CONFIRM_ARMED=1; shift ;;
    -h|--help)        usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$MODE" in
  external)
    [[ "$INGRESS_IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "external mode needs --ingress-ip <IPv4>" >&2; exit 2; } ;;
  app|vault) ;;
  attack)
    [ "$CONFIRM_ARMED" -eq 1 ] || { echo "attack mode sends a probe that triggers SOAR. Add --confirm-armed only while armed." >&2; exit 2; } ;;
  *) usage >&2; exit 2 ;;
esac

command -v timeout >/dev/null 2>&1 || { echo "needs coreutils 'timeout' (Git Bash and Linux have it)." >&2; exit 2; }
PY=""
for candidate in python3 python; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import sys' >/dev/null 2>&1; then PY=$candidate; break; fi
done

PASS=0
FAIL=0
VANTAGE=$([ "$MODE" = external ] && echo external || hostname)

# row VANTAGE TEST TARGET EXPECT OBSERVED LAYER
row() {
  local verdict=FAIL
  if [ "$5" = "$4" ]; then verdict=PASS; PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); fi
  printf '%-9s %-28s %-34s %-9s %-9s %-5s %s\n' "$1" "$2" "$3" "$4" "$5" "$verdict" "$6"
}

# http_check VANTAGE TEST URL EXPECT LAYER. Expect 200 for allowed, BLOCKED for denied (no HTTP response).
# -k: the public :443 certificate is self-signed (Key Vault, CN=blogbert-demo).
http_check() {
  local code observed
  code=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 8 "$3" 2>/dev/null)
  observed=${code:-000}
  [ "$observed" = 000 ] && observed=BLOCKED
  row "$1" "$2" "$3" "$4" "$observed" "$5"
}

# tcp_check VANTAGE TEST HOST PORT EXPECT LAYER. Expect OPEN for allowed, BLOCKED for denied.
tcp_check() {
  local observed=BLOCKED
  timeout 4 bash -c "exec 3<>/dev/tcp/$3/$4" >/dev/null 2>&1 && observed=OPEN
  row "$1" "$2" "$3:$4" "$5" "$observed" "$6"
}

# burst_check VANTAGE URL: 40 requests at concurrency 10; expects at least one 429 from nginx limit_req.
burst_check() {
  local vantage=$1 url=$2 dist s429 s200 observed=no-429
  if ! command -v hey >/dev/null 2>&1 && [ -z "$PY" ]; then
    row "$vantage" "burst /health x40 c10" "$url" 429-seen "no-tool" "install hey or python3 to run the burst test"
    return
  fi
  if command -v hey >/dev/null 2>&1; then
    dist=$(hey -n 40 -c 10 "$url" 2>/dev/null | awk '/\[[0-9]+\]/ { gsub(/[\[\]]/, ""); print $1, $2 }')
  else
    dist=$("$PY" - "$url" 40 10 <<'PY'
import collections, concurrent.futures as cf, ssl, sys, urllib.error, urllib.request
url, n, c = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
self_signed = ssl._create_unverified_context()
def hit(_):
    try:
        with urllib.request.urlopen(url, timeout=8, context=self_signed) as r:
            return r.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception:
        return 0
with cf.ThreadPoolExecutor(c) as ex:
    counts = collections.Counter(ex.map(hit, range(n)))
for code, k in sorted(counts.items()):
    print(code, k)
PY
)
  fi
  s429=$(printf '%s\n' "$dist" | awk '$1==429 {print $2}')
  s200=$(printf '%s\n' "$dist" | awk '$1==200 {print $2}')
  [ "${s429:-0}" -ge 1 ] && observed=429-seen
  row "$vantage" "burst /health x40 c10" "$url" 429-seen "$observed" "nginx limit_req app-layer throttle (200=${s200:-0}, 429=${s429:-0}); NOT Azure DDoS"
}

printf 'Task 11 proof run  %s  vantage=%s mode=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$VANTAGE" "$MODE"
printf '%-9s %-28s %-34s %-9s %-9s %-5s %s\n' VANTAGE TEST TARGET EXPECT OBSERVED VERDICT "ENFORCING LAYER"

case "$MODE" in
  external)
    http_check "$VANTAGE" "GET /health :80 redirects" "http://$INGRESS_IP/health" 301 "dnat-blogbert-ui (ipg-demo-clients) -> nginx :8080 -> https"
    http_check "$VANTAGE" "GET /health :443" "https://$INGRESS_IP/health" 200 "dnat-blogbert-ui-https (ipg-demo-clients) -> nginx :443"
    http_check "$VANTAGE" "GET /partner/status :8443" "http://$INGRESS_IP:8443/partner/status" "$PARTNER_EXPECT" \
      "dnat-partner-api (ipg-trusted-partners)"
    burst_check "$VANTAGE" "https://$INGRESS_IP/health"
    ;;
  app)
    http_check "$VANTAGE" "ALLOW vault /health" "http://$DATA_IP:5000/health" 200 "allow-web-to-vault (FW) + Allow-Web-To-Vault (nsg-data 200)"
    http_check "$VANTAGE" "ALLOW api.github.com" "https://api.github.com/zen" 200 "allow-approved-https (FW rc-app-allow 310)"
    tcp_check "$VANTAGE" "DENY outbound telnet" 1.1.1.1 23 BLOCKED "nsg-app Deny-Unsafe-Lateral-And-Cleartext (400)"
    tcp_check "$VANTAGE" "DENY outbound ssh to data" "$DATA_IP" 22 BLOCKED "nsg-app Deny-Unsafe-Lateral-And-Cleartext (400)"
    tcp_check "$VANTAGE" "DENY outbound rdp to data" "$DATA_IP" 3389 BLOCKED "nsg-app Deny-Unsafe-Lateral-And-Cleartext (400)"
    http_check "$VANTAGE" "DENY inbound probe :8081" "http://$DATA_IP:8081/probe" BLOCKED \
      "FW allow-nsg-inbound-probe passes; nsg-data Deny-NSG-Inbound-Test-8081 (400) drops"
    http_check "$VANTAGE" "DENY L7 pastebin.com" "https://pastebin.com" BLOCKED "FW deny-exfil-fqdns (rc-app-deny 300)"
    http_check "$VANTAGE" "DENY L7 httpbin.org" "https://httpbin.org/get" BLOCKED "FW deny-exfil-fqdns (rc-app-deny 300)"
    ;;
  vault)
    http_check "$VANTAGE" "LOCAL vault /health" "http://127.0.0.1:5000/health" 200 "local listener on vm-data-01"
    http_check "$VANTAGE" "LOCAL probe listener :8081" "http://127.0.0.1:8081/probe" 200 "local listener healthy (proves the inbound test is not a dead port)"
    http_check "$VANTAGE" "DENY air-gap api.github.com" "https://api.github.com/zen" BLOCKED "FW deny-data-all-routed-egress (rc-net-deny 210)"
    ;;
  attack)
    # Source is $APP_IP because this runs on vm-app-01. Expected to trip NRT Rule 1 (deny-raw-db-bypass).
    tcp_check "$VANTAGE" "SOAR trigger: raw DB probe" "$DATA_IP" 5432 BLOCKED \
      "FW deny-raw-db-bypass (rc-net-deny 210); also nsg-data 410 Deny-RawDB-Inbound"
    ;;
esac

printf 'RESULT: %d passed, %d failed  (UTC %s)\n' "$PASS" "$FAIL" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
[ "$FAIL" -eq 0 ]
