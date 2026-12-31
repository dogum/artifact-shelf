#!/bin/sh
# Builds the page into one file, dist/index.html. Needs the
# wasm32-unknown-unknown target, wasm-bindgen-cli 0.2.131 and Node.
set -e
cd "$(dirname "$0")"
# Error messages inside the engine name source files. Leave out whose computer it was.
home=$(cygpath -w "$HOME" 2>/dev/null || echo "$HOME")
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$home=~"
cargo build --profile web --target wasm32-unknown-unknown -p meltpool-web
mkdir -p dist
wasm-bindgen --target web --no-typescript --out-name meltpool --out-dir dist/engine \
  "${CARGO_TARGET_DIR:-target}/wasm32-unknown-unknown/web/meltpool_web.wasm"
node web/pack.mjs dist/engine dist/index.html
