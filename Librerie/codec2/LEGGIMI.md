Codec2 1.3.0 di David Rowe e collaboratori, https://github.com/drowe67/codec2, commit 78bad410515690eac071865dd564f1cf1c44f8db.
Licenza LGPL 2.1 (`COPYING`). I sorgenti sono quelli originali, senza modifiche: qui ci sono solo i file che servono alla libreria.
`../codec2.sh` li compila in `libcodec2.dylib`, che SDRosetta apre come libreria separata:
chi vuole può sostituire `SDRosetta.app/Contents/Frameworks/libcodec2.dylib` con una versione sua, purché rifirmi l'app con `codesign --force --deep --sign - SDRosetta.app`.
