#!/bin/sh
# Builds the kernel that boots an empty PC.   sh kernel.sh target/fortrench.elf
# Only gfortran and the linker are used: no C, no assembly, no run-time library.
set -e
cd "$(dirname "$0")"
out="$1"; obj=target/kernel; mkdir -p "$obj"
flags="-m32 -march=pentium4 -mfpmath=sse -mstackrealign -O2 -ffast-math -fno-pic -fwrapv -fno-range-check -ffree-line-length-none
  -fstack-arrays -ffunction-sections -fdata-sections -fno-stack-protector -fno-asynchronous-unwind-tables -fno-exceptions -J$obj -I$obj"
objs=""
for f in libc machine fontdata gpt art ocean sound racer brain bard film station kernel; do
  gfortran $flags -c "os/$f.f90" -o "$obj/$f.o"
  # The boot signature and the first routine need fixed addresses, so each gets a section of its own.
  objcopy --rename-section .data.boot=.boot --rename-section .text.kmain=.kmain "$obj/$f.o"
  objs="$objs $obj/$f.o"
done
ld -m elf_i386 -e 0x10000c -z noexecstack -n --gc-sections --undefined=boot --undefined=kmain --no-warn-rwx-segments \
  --section-start=.boot=0x100000 --section-start=.kmain=0x101000 -Ttext=0x110000 $objs -o "$out"
strip "$out"
echo "kernel: $(wc -c < "$out") bytes"
