Codec2 1.3.0 by David Rowe and contributors, https://github.com/drowe67/codec2, commit 78bad410515690eac071865dd564f1cf1c44f8db.
LGPL 2.1 licence (`COPYING`). The sources are the original ones, unmodified: only the files needed by the library are here.
`../codec2.sh` compiles them into `libcodec2.dylib`, which SDRosetta opens as a separate library:
anyone can replace `SDRosetta.app/Contents/Frameworks/libcodec2.dylib` with their own version, provided they re-sign the app with `codesign --force --deep --sign - SDRosetta.app`.
