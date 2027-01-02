# Roadmap

Where SDRosetta is going. It works out the mode by itself and shows what the signal says, for someone who does not want to choose a decoder. It only listens. The team keeps this page (see "Reports and who works on it" in the README), and IU2VTP decides on changes of direction. There are no dates: a thing is ready when it works. Ideas and discussion are in the [issues](https://github.com/netrace/sdrosetta/issues).

Wrong results come first, then what stops people, then what many ask for. Finishing comes before beginning.

## Now
- PACTOR-3 no longer shows a line of nonsense when noise fills a gap in an open link: no text rather than false text (#7).
- A signal that has ended no longer keeps its name when unknown noise takes its place (#30).
- A DRM broadcast is named DRM, not "steady carrier" three times, so the frequency list and the recognition agree (#39).

## Next
- An unknown signal beside a known one is still shown when the known one sits near the edge of the radio's filter (#28).
- A version whose full trial finds false unknown signals is stopped before it reaches you (#29).
- The trial of the real recordings gives the same answer on every computer, so a good version is not stopped for nothing and a bad one is not let through (#34).
- On the FT8 page the count of signals heard is no longer called "stations", so it no longer seems to disagree with Messages and Callsigns (#3).
- The signal page says where a time signal, DGPS beacon or HFDL ground station is, and how far it is from the receiver. This appears only when the place is certain (#37).

## Later
- No false warning and no long silence when the Mac's sound system answers slowly, and starting to listen never holds the window (#36).
- The PACTOR lost-letters mark appears only where letters were really lost, even in rare turns of a link (#35).
- FreeDV RADE, the new neural voice mode, is named as itself and never as another FreeDV mode. This waits for a real recording (#40).
- VHF FM voice shows its CTCSS tone or DCS code (#33).
- Fewer false readings: MFSK32 callsigns after a crash of static (#11), STANAG 4539 on the noise after CW (#31), prosigns taken for callsign suffixes (#18).
- The README shows the app on Windows and has up-to-date pictures and links (#9, #15, #16).
- The benches no longer leave their audio clips on the disk (#14), and the test pictures of the settings show the right tab (#13).
- Waiting for IU2VTP: whether a small neural network recognises the known modes better than today (#32); comparing your antenna with a KiwiSDR on the same FT8 messages, which needs a second receiver running beside the first (#38); quicker review and test of the team's work (#27).

## Tried and dropped
- **An evening tour of known frequencies on someone else's KiwiSDR.** The idea was that the app would tune a list of known stations by itself, one after the other. In the trial only 1 of 6 was recognised in 40 seconds, and each needs 60 to 90 seconds to be recognised reliably. A tour that long holds a shared receiver for many minutes, which goes against the limits that KiwiSDR owners set.
- **DRM audio.** It is not planned: its codecs (AAC, xHE-AAC) carry patent licences of their own. DRM is named, and its station name may follow, but its sound is not played (#39).
