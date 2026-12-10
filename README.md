# Tape Recorder

Two tape reels in the Omarchy bar for sampling your microphone, whatever
your computer is playing, or both.

- **Record**: one big button. Or right-click the bar icon to start and stop
  without opening anything. Recording keeps going with the popout closed; the
  bar reels turn red and spin, and the running time shows beside them.
- **Watch it**: in the popout the tape runs off the rim of one reel and
  folds up and down between the two, each fold reaching as far as the sound
  is loud. New folds drop in with a soft bounce; they stand near-upright and
  never cross each other. The whole take always stays on the tape; as it
  grows, it zooms out: the folds get closer and thinner, then their tops
  and bottoms warp onto a smooth, rounded waveform, so a long take reads
  like a tightly folded noodle seen from far away.
- **Select**: press anywhere on the tape and drag left or right to pick the
  part you want; the handles nudge either end. Preview with the play button
  (or Space).
- **Keep it**: drag the clip chip straight into a Files folder or a DAW,
  click the chip to copy the file (then Ctrl+V in any folder), or hit
  **Save** to drop it into `~/Music/sampleplugin` as
  `sample-YYYYMMDD-HHMMSS.wav`.
- **Sources**: the mic and speaker toggles in the header pick what to record:
  the microphone (on by default), system audio (off by default), or both
  mixed. Remembered between sessions. If a source stops mid-take (a mic
  unplugged, say), the header says which one stopped and why; with both
  sources on the take carries on with the other, and with one it ends
  there, keeping everything recorded up to that point.

Clips are 48 kHz, 16-bit stereo WAV.

## Install

```bash
omarchy plugin add https://github.com/CallumLees/omarchy-tape-recorder --enable
```

Or install it from the plugin marketplace.

## Usage

| Where | Action |
|---|---|
| Bar icon, left click | Open / close the popout |
| Bar icon, right click | Start / stop recording |
| Popout, Enter or Space | Record / stop; on a finished take, preview |
| Popout, S | Save the cropped clip |
| Popout, M | Toggle the microphone |
| Popout, A | Toggle system audio |
| Popout, Delete or X | Discard the take |
| Click the save-folder line | Open the folder |

Starting a new recording replaces a take you have not saved.

### Keybind

Tape Recorder answers shell IPC, so you can bind recording to a key:

```bash
omarchy-shell taperecorder toggle   # start / stop
omarchy-shell taperecorder save     # save the current crop
omarchy-shell taperecorder status   # JSON state
```

## Settings

In the bar's widget settings:

- **Save folder**: where Save puts clips. Empty means `~/Music/sampleplugin`.
- **Longest take (minutes)**: a safety cap, 10 by default (about 11 MB per
  minute).

## Dependencies

Nothing extra on a stock Omarchy install:

- `python3` (standard library only) for the recording helper in `bin/taperecorder`
- `parec` (PipeWire's PulseAudio layer) to capture the output monitor and mic
- `pw-play` for previews
- `wl-copy` and `xdg-open` for copying the clip and opening the folder

No network access. The working take lives in
`~/.cache/clumzeez.taperecorder/` and is removed when you discard it.

## Remove

```bash
omarchy plugin remove clumzeez.taperecorder
rm -rf ~/.config/omarchy/plugins/clumzeez.taperecorder ~/.cache/clumzeez.taperecorder
```

Saved clips in `~/Music/sampleplugin` are yours and are left alone.

## License

MIT. See [LICENSE](LICENSE).
