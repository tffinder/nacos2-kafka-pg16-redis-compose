#!/usr/bin/env bash
# Export architecture-specific Docker images and a complete offline deployment kit.
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
arch="${1:-arm64}"
case "$arch" in
  arm64|amd64) ;;
  *) echo "Usage: bash scripts/export-images.sh [arm64|amd64] [output-directory]" >&2; exit 2 ;;
esac
for tool in docker tar gzip sha256sum; do
  command -v "$tool" >/dev/null
done
cd "$ROOT_DIR"

# List images without reading the private .env or requiring real credentials.
image_list="$(
  POSTGRES_PASSWORD=export-placeholder REDIS_PASSWORD=export-placeholder \
  NACOS_AUTH_TOKEN=export-placeholder NACOS_AUTH_IDENTITY_KEY=export-placeholder \
  NACOS_AUTH_IDENTITY_VALUE=export-placeholder \
  docker compose --env-file env.sample -f compose.yaml -f "compose.${arch}.yaml" config --images
)"
mapfile -t images <<< "$image_list"
[[ ${#images[@]} -eq 4 && -n "${images[0]}" ]]

output_dir="${2:-$ROOT_DIR/dist}"
mkdir -p -- "$output_dir"
output_dir="$(cd -- "$output_dir" && pwd)"
package="stack-linux-${arch}"
bundle_dir="$output_dir/$package"
archive="$output_dir/${package}-offline.tar.gz"
if [[ -e "$bundle_dir" || -L "$bundle_dir" || -e "$archive" || -e "$archive.part" ]]; then
  echo "Output already exists; choose a new output directory: $output_dir" >&2
  exit 1
fi
mkdir -- "$bundle_dir"
mkdir -- "$bundle_dir/images" "$bundle_dir/scripts"
printf '%s\n' "$arch" > "$bundle_dir/ARCH"
: > "$bundle_dir/images.tsv"

for image in "${images[@]}"; do
  docker pull --platform "linux/$arch" "$image"
  platform="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image")"
  [[ "$platform" == "linux/$arch" ]] || {
    echo "Wrong image platform for $image: $platform" >&2
    exit 1
  }
  image_id="$(docker image inspect --format '{{.Id}}' "$image")"
  filename="${image//\//_}"
  filename="${filename//:/_}-linux-${arch}.tar"
  docker image save --output "$bundle_dir/images/$filename.part" "$image"
  mv -- "$bundle_dir/images/$filename.part" "$bundle_dir/images/$filename"
  printf '%s\t%s\t%s\t%s\n' "$filename" "$image" "$platform" "$image_id" >> "$bundle_dir/images.tsv"
  echo "Exported $image ($platform)"
done
docker image inspect "${images[@]}" > "$bundle_dir/images.json"

# Explicit allowlist: never copy .env, credentials, data volumes or local helpers.
cp -- compose.yaml "compose.${arch}.yaml" compose.kafka-host.yaml env.sample README.md LICENSE "$bundle_dir/"
cp -- scripts/init-env.sh scripts/smoke-test.sh scripts/load-images.sh "$bundle_dir/scripts/"
(
  cd "$bundle_dir"
  sha256sum ARCH images.tsv images.json compose.yaml "compose.${arch}.yaml" \
    compose.kafka-host.yaml env.sample README.md LICENSE scripts/*.sh images/*.tar > SHA256SUMS
)
tar -czf "$archive.part" -C "$output_dir" "$package"
mv -- "$archive.part" "$archive"
(
  cd "$output_dir"
  sha256sum "${package}-offline.tar.gz" > "SHA256SUMS-${arch}.txt"
)
printf 'Offline bundle: %s\nChecksum file: %s/SHA256SUMS-%s.txt\n' "$archive" "$output_dir" "$arch"
