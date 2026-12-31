#!/bin/sh
# Builds the browser version from the same source, with browser/machine.f90 in place of os/machine.f90.
#   sh browser/make.sh target/fortrench.wasm
# LLVM's Fortran compiler has no WebAssembly output yet, so it makes its own 32-bit intermediate form,
# which is relabelled and handed to LLVM's WebAssembly back end.
set -e
cd "$(dirname "$0")/.."
out="$1"; obj=target/browser; mkdir -p "$obj"
features="+simd128,+bulk-memory,+nontrapping-fptoint,+sign-ext"
objs=""
for f in browser/fontdata browser/memory browser/machine os/gpt os/brain os/art os/ocean os/sound os/racer os/bard os/film os/station browser/web; do
  o="$obj/$(basename $f)"
  flang-20 --target=i686-unknown-linux-gnu -march=pentium4 -O2 -ffast-math -J"$obj" -I"$obj" -S -emit-llvm "$f.f90" -o "$o.ll"
  sed -i -E 's/^target triple = .*/target triple = "wasm32-unknown-unknown"/
    s/^target datalayout = .*/target datalayout = "e-m:e-p:32:32-p10:8:8-p20:8:8-i64:64-i128:128-n32:64-S128-ni:1:10:20"/
    s/"target-cpu"="[^"]*"//g; s/"tune-cpu"="[^"]*"//g
    s/"target-features"="[^"]*"/"target-features"="'"$features"'"/g' "$o.ll"
  # The tables that describe derived types hold 64-bit addresses, which a 32-bit target rejects. Nothing reads them.
  sed -i -E '/^@/s/ptrtoint \(ptr @[^ ]+ to i64\)/0/g' "$o.ll"
  llc-20 -O3 -mtriple=wasm32 -mattr="$features" -filetype=obj "$o.ll" -o "$o.o"
  objs="$objs $o.o"
done
wasm-ld-20 --no-entry --export-memory --allow-undefined --initial-memory=33554432 -z stack-size=8388608 --stack-first --gc-sections -O2 \
  --export=web_start --export=web_step --export=web_screen --export=web_tape --export=web_head --export=web_touch --export=web_key $objs -o "$out"
llvm-strip-20 "$out"
echo "browser build: $(wc -c < "$out") bytes"
