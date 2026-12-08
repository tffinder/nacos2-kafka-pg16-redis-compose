#!/usr/bin/env bash
# Verify and load every image in an extracted offline deployment bundle.
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
for tool in docker sha256sum; do
  command -v "$tool" >/dev/null
done
[[ -f ARCH && -f images.tsv && -f SHA256SUMS ]] || {
  echo "Run this script from an extracted offline bundle, not the source checkout." >&2
  exit 1
}
read -r arch < ARCH
case "$arch" in
  arm64|amd64) ;;
  *) echo "Unsupported bundle architecture: $arch" >&2; exit 1 ;;
esac
host_platform="$(docker info --format '{{.OSType}}/{{.Architecture}}')"
case "$arch:$host_platform" in
  arm64:linux/arm64|arm64:linux/aarch64|amd64:linux/amd64|amd64:linux/x86_64) ;;
  *) echo "Bundle linux/$arch does not match Docker host $host_platform." >&2; exit 1 ;;
esac
sha256sum --check SHA256SUMS
count=0
while IFS=$'\t' read -r filename image platform expected_id; do
  [[ "$filename" != */* && "$filename" == *.tar && "$platform" == "linux/$arch" ]]
  docker image load --input "images/$filename"
  actual_platform="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image")"
  actual_id="$(docker image inspect --format '{{.Id}}' "$image")"
  [[ "$actual_platform" == "$platform" && "$actual_id" == "$expected_id" ]] || {
    echo "Imported image does not match the bundle manifest: $image" >&2
    exit 1
  }
  count=$((count + 1))
  echo "Verified imported image: $image ($actual_platform)"
done < images.tsv
[[ "$count" -eq 4 ]]
printf 'All four linux/%s images loaded.\n' "$arch"
printf 'Next: bash scripts/init-env.sh\n'
printf 'Then: docker compose -f compose.yaml -f compose.%s.yaml up -d --pull never --wait --wait-timeout 300\n' "$arch"
