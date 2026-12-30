#!/bin/bash
# Builds for Windows, with MinGW's gcc: mbe.dll and codec2.dll (digital voice), rtlsdr.dll (sticks, with libusb inside) and rtl_433.exe (sensors). Usage, in Git Bash: windows.sh FOLDER
set -e; mkdir -p "$1"; O=$(cd "$1" && pwd); cd "$(dirname "$0")"; T=$(mktemp -d); J=$(nproc)
compile() { local t=$1; shift; mkdir -p "$t"; xargs -d '\n' -P "$J" -I{} sh -c 'c=$1; o=$2/$(basename "$1" .c).o; shift 2; gcc "$@" -c "$c" -o "$o"' _ {} "$t" "$@"; }
printf '%s\n' mbelib/*.c | compile "$T/mbe" -O3 -w -Imbelib; gcc -shared -static-libgcc -o "$O/mbe.dll" "$T"/mbe/*.o -Wl,--export-all-symbols; echo mbe.dll
D=codec2; G=$T/gen; mkdir -p "$G/codec2" "$T/c2"
printf '#ifndef CODEC2_HAVE_VERSION\n#define CODEC2_HAVE_VERSION\n#define CODEC2_VERSION_MAJOR 1\n#define CODEC2_VERSION_MINOR 3\n#define CODEC2_VERSION_PATCH 0\n#define CODEC2_VERSION "1.3.0"\n#endif\n' > "$G/codec2/version.h"
gcc -O1 -w -std=gnu11 -I$D -I"$G" -o "$G/gen" $D/generate_codebook.c; B=$D/codebook
"$G/gen" lsp_cb $B/lsp{1..10}.txt > "$G/codebook.c"; "$G/gen" lsp_cbd $B/dlsp{1..10}.txt > "$G/codebookd.c"; "$G/gen" lsp_cbjmv $B/lspjmv{1..3}.txt > "$G/codebookjmv.c"
"$G/gen" ge_cb $B/gecb.txt > "$G/codebookge.c"; "$G/gen" newamp1vq_cb $B/train_120_{1,2}.txt > "$G/codebooknewamp1.c"; "$G/gen" newamp1_energy_cb $B/newamp1_energy_q.txt > "$G/codebooknewamp1_energy.c"
printf '%s\n' $D/*.c "$G"/*.c | grep -v generate_codebook | compile "$T/c2" -O3 -w -std=gnu11 -DGIT_HASH='"1.3.0"' -I$D -I"$G"; gcc -shared -static -static-libgcc -o "$O/codec2.dll" "$T"/c2/*.o -Wl,--export-all-symbols; echo codec2.dll
printf '%s\n' libusb/*.c libusb/os/*windows*.c rtlsdr/*.c | compile "$T/usb" -O2 -w -std=gnu11 -Ilibusb/windows -Ilibusb -Ilibusb/os -Irtlsdr -Drtlsdr_STATIC
gcc -shared -static -static-libgcc -o "$O/rtlsdr.dll" "$T"/usb/*.o -Wl,--export-all-symbols -lpthread; echo rtlsdr.dll
printf '%s\n' rtl_433/src/*.c rtl_433/src/devices/*.c rtl_433/src/getopt/*.c | compile "$T/433" -O2 -w -std=gnu11 -DTHREADS -D_WIN32_WINNT=0x0601 -Irtl_433/include -Irtl_433/src/getopt
gcc -static -o "$O/rtl_433.exe" "$T"/433/*.o -lws2_32 -lnetapi32 -lpthread; echo rtl_433.exe
rm -rf "$T"; ls -l "$O"
