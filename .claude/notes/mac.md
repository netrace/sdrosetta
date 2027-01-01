# Notes: the Mac's window
One line each: date, ticket, what was learnt, how it is known. Rules in `.claude/skills/round/developer.md`.

- 01/01/2027, #23: any call that talks to the sound system (`AVAudioEngine.mainMixerNode`, `start`, `AVCaptureDevice.default`, `DiscoverySession`) can wait 30 s when it is stuck: never on the main thread. `--stuck-sound` in a test copy pretends it and prints every such call made on the main thread (a new one must pass through `Stuck.hold`); `--sound-check` tries the loudspeaker alone. Measured: first input list 94 ms on this Mac, window 3.4 s late with the pretend.
