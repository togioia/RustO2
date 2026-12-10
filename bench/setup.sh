#!/usr/bin/env bash
# Build the static musl binaries and assemble the benchmark lab.
#
#   bash bench/setup.sh          # reuse an existing build if present
#   bash bench/setup.sh --build  # force a rebuild from the working tree
#
# Nothing is installed on the host: the build runs in the official Rust image.
# Sources are copied to $SRC because compiling on /mnt is much slower.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LAB="${LAB:-$HOME/rusto2-lab}"
SRC="${SRC:-$HOME/rusto2-src}"
MUSL_DIR="$SRC/target/x86_64-unknown-linux-musl/release"
FORCE="${1:-}"

mkdir -p "$LAB/data" "$LAB/results" "$SRC"

if [ "$FORCE" = "--build" ] || [ ! -x "$MUSL_DIR/rusto2-gw" ]; then
  echo "[setup] copying sources to $SRC"
  tar --exclude=./target --exclude=./.git -cf - -C "$ROOT" . | tar -xf - -C "$SRC"
  echo "[setup] building static musl binaries"
  bash "$ROOT/bench/build_musl.sh"
fi

cp "$MUSL_DIR/rusto2-gw" "$MUSL_DIR/rusto2-is" "$LAB/"

if [ ! -x "$LAB/go-httpbin" ]; then
  if [ -x "$HOME/rusto2-bench/go-httpbin" ]; then
    cp "$HOME/rusto2-bench/go-httpbin" "$LAB/go-httpbin"
  else
    echo "[setup] go-httpbin not found; download it from" >&2
    echo "        https://github.com/mccutchen/go-httpbin/releases" >&2
    exit 1
  fi
fi

cp "$ROOT/bench/gw.yaml" "$ROOT/bench/gw-artifacts.yaml" "$ROOT/bench/gw-soak.yaml" \
   "$ROOT/bench/is.yaml" "$LAB/"

rm -rf "$LAB/examples-wso2"
cp -r "$ROOT/examples/wso2" "$LAB/examples-wso2"
# The demo artifacts point at the Compose service name; the native lab uses
# loopback ports instead.
find "$LAB/examples-wso2" -type f \( -name '*.xml' -o -name '*.yaml' \) -print0 \
  | xargs -0 sed -i 's|http://httpbin:8080|http://127.0.0.1:28081|g'

echo "[setup] lab ready at $LAB"
ls -la "$LAB"
