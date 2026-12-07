#!/usr/bin/env bash
# Functional checks for a fresh, disposable instance; does not delete data.
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
arch="${1:-amd64}"
case "$arch" in
  amd64|arm64) ;;
  *) echo "Usage: bash scripts/smoke-test.sh [amd64|arm64]" >&2; exit 2 ;;
esac
command -v python3 >/dev/null
command -v openssl >/dev/null
compose=(docker compose -f compose.yaml -f "compose.${arch}.yaml")

"${compose[@]}" config -q
"${compose[@]}" up -d --wait --wait-timeout 300

pg_result="$("${compose[@]}" exec -T postgres sh -ec \
  'PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atqc "SELECT 1"')"
[[ "$pg_result" == 1 ]]
echo "PostgreSQL authenticated query: OK"

"${compose[@]}" exec -T redis sh -ec \
  'export REDISCLI_AUTH="$REDIS_PASSWORD"; redis-cli -e SET compose-smoke ok >/dev/null; test "$(redis-cli -e GET compose-smoke)" = ok'
echo "Redis authenticated write/read: OK"

topic="compose-smoke-$(date +%s)"
"${compose[@]}" exec -T kafka /opt/kafka/bin/kafka-topics.sh \
  --bootstrap-server kafka:9092 --create --topic "$topic" \
  --partitions 1 --replication-factor 1
printf '%s\n' compose-smoke-ok | "${compose[@]}" exec -T kafka \
  /opt/kafka/bin/kafka-console-producer.sh --bootstrap-server kafka:9092 --topic "$topic"
message="$("${compose[@]}" exec -T kafka /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server kafka:9092 --topic "$topic" --from-beginning \
  --max-messages 1 --timeout-ms 30000)"
[[ "$message" == compose-smoke-ok ]]
echo "Kafka topic and message round trip: OK"

nacos_test_password="$(openssl rand -hex 24)"
if [[ "${GITHUB_ACTIONS:-false}" == true ]]; then
  echo "::add-mask::$nacos_test_password"
fi
"${compose[@]}" exec -T nacos curl -fsS -X POST \
  http://127.0.0.1:8848/nacos/v1/auth/users/admin \
  --data-urlencode "password=$nacos_test_password" | \
  python3 -c 'import json,sys; data=json.load(sys.stdin); assert data.get("username")=="nacos", "Nacos admin initialization failed; use a fresh test instance"'
"${compose[@]}" exec -T nacos curl -fsS -X POST \
  http://127.0.0.1:8848/nacos/v1/auth/users/login \
  --data-urlencode username=nacos --data-urlencode "password=$nacos_test_password" | \
  python3 -c 'import json,sys; data=json.load(sys.stdin); assert data.get("accessToken"), "Nacos login failed"'
echo "Nacos admin initialization and login: OK"
echo "All checks passed for $arch. Containers and test data are retained."
