#!/bin/zsh
# Builds codec2 (FreeDV digital voice) into .build/libcodec2.dylib. Does nothing if the library is newer than the sources.
set -e; cd "${0:A:h}/.."; D=$PWD/Libraries/codec2; O=$PWD/.build/libcodec2.dylib; T=$PWD/.build/codec2
[[ -f $O && -z $(find $D $0 -newer $O -type f) ]] && exit 0
rm -rf $T; mkdir -p $T/codec2; A=(-arch arm64 -arch x86_64); F=($A -O3 -std=gnu11 -fPIC -w -mmacosx-version-min=12.0 -DGIT_HASH='"1.3.0"' -I$D -I$T)
print '#ifndef CODEC2_HAVE_VERSION\n#define CODEC2_HAVE_VERSION\n#define CODEC2_VERSION_MAJOR 1\n#define CODEC2_VERSION_MINOR 3\n#define CODEC2_VERSION_PATCH 0\n#define CODEC2_VERSION "1.3.0"\n#endif' > $T/codec2/version.h
cc -O1 -w -std=gnu11 -I$D -I$T -o $T/gen $D/generate_codebook.c -lm; B=$D/codebook
$T/gen lsp_cb $B/lsp{1..10}.txt > $T/codebook.c; $T/gen lsp_cbd $B/dlsp{1..10}.txt > $T/codebookd.c; $T/gen lsp_cbjmv $B/lspjmv{1..3}.txt > $T/codebookjmv.c
$T/gen ge_cb $B/gecb.txt > $T/codebookge.c; $T/gen newamp1vq_cb $B/train_120_{1,2}.txt > $T/codebooknewamp1.c; $T/gen newamp1_energy_cb $B/newamp1_energy_q.txt > $T/codebooknewamp1_energy.c
print -l $D/*.c(N) $T/*.c | grep -v generate_codebook | xargs -P 4 -I{} sh -c 'c=$1; o=$2/$(basename "$1" .c).o; shift 2; cc "$@" -c "$c" -o "$o"' _ {} $T $F
cc $A -dynamiclib -mmacosx-version-min=12.0 -install_name @rpath/libcodec2.dylib -o $O $T/*.o -lm; echo "Done: $O"
