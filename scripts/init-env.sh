#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -e .env || -L .env ]]; then
  echo "Refusing to overwrite existing .env. Back it up or remove it first." >&2
  exit 1
fi
if ! command -v openssl >/dev/null 2>&1; then
  echo "OpenSSL is required to generate secrets." >&2
  exit 1
fi

postgres_password="$(openssl rand -hex 24)"
redis_password="$(openssl rand -hex 24)"
nacos_token="$(openssl rand -base64 32 | tr -d '\r\n')"
identity_key="$(openssl rand -hex 16)"
identity_value="$(openssl rand -hex 16)"
kafka_cluster_id="$(openssl rand -base64 16 | tr '+/' '-_' | tr -d '=\r\n')"

umask 077
set -o noclobber
cat > .env <<EOF
COMPOSE_PROJECT_NAME=nacos-stack
TZ=Asia/Shanghai
BIND_ADDRESS=127.0.0.1

POSTGRES_DB=app
POSTGRES_USER=app
POSTGRES_PASSWORD=${postgres_password}
POSTGRES_PORT=5432

REDIS_PASSWORD=${redis_password}
REDIS_PORT=6379

KAFKA_CLUSTER_ID=${kafka_cluster_id}
KAFKA_EXTERNAL_HOST=127.0.0.1
KAFKA_EXTERNAL_PORT=9094

NACOS_HTTP_PORT=8848
NACOS_GRPC_PORT=9848
NACOS_AUTH_TOKEN=${nacos_token}
NACOS_AUTH_IDENTITY_KEY=${identity_key}
NACOS_AUTH_IDENTITY_VALUE=${identity_value}
NACOS_JVM_XMS=512m
NACOS_JVM_XMX=768m
NACOS_JVM_XMN=256m
EOF
chmod 600 .env

echo "Created $ROOT_DIR/.env with fresh credentials (file mode 600)."
echo "Keep .env private; it is excluded from Git. Back it up in a password manager."
