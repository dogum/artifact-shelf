#!/bin/sh
# Compiles the Fortran twice, for a bare PC and for the browser, and packs both into one page: dist/index.html
set -e
cd "$(dirname "$0")"
mkdir -p dist target
sh kernel.sh target/fortrench.elf
sh browser/make.sh target/fortrench.wasm
node page/pack.mjs target dist/index.html
