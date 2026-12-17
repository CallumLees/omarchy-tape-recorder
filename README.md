# Tape Recorder

![Tape Recorder: record a line from a film, cut it on the tape, eject it and drop it into a DAW](preview.gif)

A little cassette in the Omarchy bar for sampling your microphone, whatever
your computer is playing, or both. Click it and it opens up full size, in
a cassette's own 100.4 × 63.8 mm proportions: a label, a window onto the
reels, and the tape between them as the waveform.

- **Record**: one chunky push key. Or right-click the bar icon to start
  and stop without opening anything: starting shows a short label under the
  icon naming what's being recorded ("Recording microphone", "…microphone
  and system audio"), and if no source is on it turns the microphone on
  rather than refusing. Recording keeps going with the popout closed; the
  bar cassette turns red, its hubs spin, and the running time shows beside
  it.
- **Watch it**: in the popout the tape leaves the full reel and crosses the
  window to the empty one, and the tape itself is the waveform: it folds up
  and down, each fold as tall as the sound is loud, and silence stays flat
  on the tape line. New folds rise out of the tape at the take's end. The
  whole take is always in the window: once it fills the gap it closes up
  evenly as it grows, the folds getting closer and thinner until they are
  one solid, rounded waveform. The reels turn at the tape's speed and the
  tape winds from one to the other: quickly at first, so even a short take
  moves some across, then ever more slowly, all of it over by ten minutes. Stop, and the take stays where it is, ready
  to trim.
- **Select**: press anywhere on the tape and drag left or right to pick the
  part you want; the handles move either end, and a double-click on the
  tape selects the whole take again. Preview with the play key (or Space).
- **Keep it**: the save key drops the clip into `~/Music/sampleplugin`
  as `sample-YYYYMMDD-HHMMSS.wav`. The folder key beside it shows and
  changes that folder: type a path and press Enter, or open the folder
  from the key beside it. The **eject** key copies the file (Ctrl+V in any
  folder) and pushes a little cassette up from behind it: drag that
  straight into a Files folder or a DAW.
- **Name it**: the file name sits under the tape. Click it (or press
  **R**) to change it: Enter keeps, Escape cancels, clicking anywhere else
  keeps it too. Or click the strip of tape on the ejected cassette and
  write the new name there: the writing gets smaller as the name gets
  longer. The new name sticks
  when you move the selection to a different part of the take, and the
  next recording starts from the timestamped default again.
- **Sources**: a slide switch beside the record key for each source,
  with a red lamp lit when it is on: the microphone (on by
  default), system audio (off by default), or both mixed. Remembered
  between sessions. If a source stops mid-take (a mic unplugged, say), its
  lamp goes out and the line under the name says which one stopped and
  why; with both sources on the take carries on with the other, and with
  one it ends there, keeping everything recorded up to that point.
- **Red in every theme**: the record key, the lamps and the bar's cassette
  while recording take the theme's own red. A theme whose red is not a
  red (Hackerman, Lumon, Vantablack, White...) gets one mixed to suit it.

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
| Bar icon, right click | Start / stop recording (a short popup names the source; arms the mic if none is on) |
| Popout, Enter or Space | Record / stop; on a finished take, preview |
| Popout, S | Save the cropped clip |
| Popout, R, or click the file name | Rename the clip (Enter keeps, Escape cancels) |
| Popout, click the cassette's tape | Rename the clip on the tape itself |
| Popout, E | Eject: copy the clip and bring up the cassette to drag out |
| Popout, M | Toggle the microphone |
| Popout, A | Toggle system audio |
| Popout, Left / Right | Move the selection by half a second |
| Popout, Shift+Left / Right | Extend or shrink the selection's end |
| Popout, Delete or X | Discard the take |
| Popout, double-click the tape | Select the whole take again |
| Folder key beside Save | Change where clips are saved (the editor's folder key opens that folder) |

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
- **Longest take (minutes)**: 0 by default, which means no limit: a take
  runs until you stop it. Set a number and takes stop by themselves after
  that long. Either way a take ends early if the disk is nearly full (under
  256 MB free) or at the most a WAV file can hold, about 6 hours. Takes
  use about 11 MB per minute.

## Compatibility

Omarchy 4.0.6 or newer (the releases with the plugin shell). Written
against 4.6; on 4.5 and older, dragging a clip out of the popout may not
reach the window underneath, so use click-to-copy or Save there, and on
4.0 the animations ignore the "reduce motion" setting, which those
releases do not have.

DAWs running under XWayland (Ableton Live, anything under Wine) take the
clip by drag only: they never read files from the clipboard, so Ctrl+V
does nothing there. Hyprland up to 0.57 loses a drag on its way into an
XWayland window when the clipboard holds something. The plugin works
around that by nudging the pointer onto the cassette and straight back
as the drag enters such a window, so expect a one-frame pointer flicker.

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
