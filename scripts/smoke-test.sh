#!/usr/bin/env bash
# Functional checks for a fresh, disposable instance; does not delete data.
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
arch="${1:-amd64}"
network_mode="${2:-bridge}"
case "$arch:$network_mode" in
  amd64:bridge|arm64:bridge|amd64:host|arm64:host) ;;
  *) echo "Usage: bash scripts/smoke-test.sh [amd64|arm64] [bridge|host]" >&2; exit 2 ;;
esac
command -v python3 >/dev/null
command -v openssl >/dev/null
compose=(docker compose -f compose.yaml -f "compose.${arch}.yaml")
kafka_bootstrap=kafka:9092
if [[ "$network_mode" == host ]]; then
  compose+=(-f compose.kafka-host.yaml)
  kafka_bootstrap=127.0.0.1:9092
fi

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
  --bootstrap-server "$kafka_bootstrap" --create --topic "$topic" \
  --partitions 1 --replication-factor 1
printf '%s\n' compose-smoke-ok | "${compose[@]}" exec -T kafka \
  /opt/kafka/bin/kafka-console-producer.sh --bootstrap-server "$kafka_bootstrap" --topic "$topic"
message="$("${compose[@]}" exec -T kafka /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server "$kafka_bootstrap" --topic "$topic" --from-beginning \
  --max-messages 1 --timeout-ms 30000)"
[[ "$message" == compose-smoke-ok ]]
echo "Kafka topic and message round trip: OK"

if [[ "$network_mode" == host ]]; then
  advertised="$("${compose[@]}" exec -T kafka printenv KAFKA_ADVERTISED_LISTENERS)"
  external_address="${advertised##*EXTERNAL://}"
  kafka_image="$("${compose[@]}" images -q kafka)"
  client_network="${KAFKA_TEST_CLIENT_NETWORK:-host}"
  client=(docker run --rm --pull never --platform "linux/$arch" --network "$client_network")
  external_topic="${topic}-external"
  "${client[@]}" --entrypoint /opt/kafka/bin/kafka-topics.sh "$kafka_image" \
    --bootstrap-server "$external_address" --create --topic "$external_topic" \
    --partitions 1 --replication-factor 1
  printf '%s\n' compose-external-ok | "${client[@]}" -i \
    --entrypoint /opt/kafka/bin/kafka-console-producer.sh "$kafka_image" \
    --bootstrap-server "$external_address" --topic "$external_topic"
  external_message="$("${client[@]}" --entrypoint /opt/kafka/bin/kafka-console-consumer.sh "$kafka_image" \
    --bootstrap-server "$external_address" --topic "$external_topic" --from-beginning \
    --max-messages 1 --timeout-ms 30000)"
  [[ "$external_message" == compose-external-ok ]]
  echo "Kafka host external listener ($client_network client): OK"
fi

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
