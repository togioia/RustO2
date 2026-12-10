#!/usr/bin/env bash
set -euo pipefail
SRC="${SRC:-$HOME/rusto2-src}"
docker run --rm -v "$SRC:/src" -w /src \
  -e DEBIAN_FRONTEND=noninteractive \
  -e CARGO_HOME=/usr/local/cargo \
  -e PATH=/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  rust:1.99-slim bash -c '
    set -e
    apt-get update -qq
    apt-get install -y -qq musl-tools >/dev/null
    rustup target add x86_64-unknown-linux-musl >/dev/null 2>&1
    export CC_x86_64_unknown_linux_musl=musl-gcc
    export CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER=musl-gcc
    cargo build --release --target x86_64-unknown-linux-musl
  ' 2>&1 | tail -30
