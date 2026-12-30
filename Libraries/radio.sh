#!/bin/zsh
# Builds the RTL-SDR driver (with libusb inside) into .build/librtlsdr.dylib, rtl_433 into .build/rtl_433 and the voice codecs into .build/libmbe.dylib. Does nothing if they are newer than the sources.
set -e; cd "${0:A:h}/.."; L=$PWD/Libraries; B=$PWD/.build; V=(-arch arm64 -arch x86_64 -mmacosx-version-min=12.0);      # both kinds of Mac in one file
mkdir -p $B
fresh() { [[ -f $1 && -z $(find $2 $L/radio.sh -newer $1 -type f) ]] }
compile() {      # folder for the objects, flags…, reads the list of sources
    local t=$1; shift; mkdir -p $t; xargs -P 4 -I{} sh -c 'c=$1; o=$2/$(basename "$1" .c).o; shift 2; cc "$@" -c "$c" -o "$o"' _ {} $t "$@"
}
if ! fresh $B/librtlsdr.dylib $L/rtlsdr || ! fresh $B/librtlsdr.dylib $L/libusb; then
    T=$B/rtlsdr; F=(-O2 -w -fPIC $V -Dlibusb_STATIC -DENABLE_LOGGING -I$L/libusb -I$L/rtlsdr)
    print -l $L/libusb/*.c $L/libusb/os/{darwin_usb,events_posix,threads_posix}.c $L/rtlsdr/*.c | compile $T $F
    cc -dynamiclib $V -install_name @rpath/librtlsdr.dylib -o $B/librtlsdr.dylib $T/*.o -framework IOKit -framework CoreFoundation -framework Security; echo "Done: librtlsdr.dylib"
fi
if ! fresh $B/rtl_433 $L/rtl_433; then
    T=$B/rtl433; F=(-O2 -w -std=gnu11 $V -DTHREADS -I$L/rtl_433/include)
    print -l $L/rtl_433/src/*.c $L/rtl_433/src/devices/*.c | compile $T $F
    cc $V -o $B/rtl_433 $T/*.o -lm; echo "Done: rtl_433"
fi
if ! fresh $B/libmbe.dylib $L/mbelib; then
    T=$B/mbelib; print -l $L/mbelib/*.c | compile $T -O3 -w -fPIC $V -I$L/mbelib
    cc -dynamiclib $V -install_name @rpath/libmbe.dylib -o $B/libmbe.dylib $T/*.o -lm; echo "Done: libmbe.dylib"
fi
