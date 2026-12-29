# SonicVisualZ

A music visualizer for macOS, rendered with Metal. It listens to whatever the Mac is playing
(Music, Spotify, a browser, …) and drives nineteen shader presets with it.

## Build and run

```bash
./build.sh
```

```bash
open build/SonicVisualZ.app
```

Requires macOS 14.2 or later and the Xcode command line tools. On first launch macOS asks for
permission to record system audio; the app only analyses it, nothing is stored.

## Controls

| Key | Action |
| --- | --- |
| ← / → | Previous / next preset |
| 1 – 9 | Jump to a preset |
| Space | Toggle automatic preset changes (every ~40 s, on a beat) |
| F, double-click | Leave or re-enter full screen (the app opens full screen; Esc also leaves it) |
| D | Built-in demo groove instead of system audio |

Move the mouse to show the control bar.

## Writing your own presets

A preset is one Metal shader function, `float3 render(Ctx c)`, returning linear HDR colour.
`Shaders/Common.metal` documents what is available: band energies, beat pulse, music-driven
clocks, beat phase and tempo, kick and snare hits, the spectrum, the waveform, two seconds of spectrum history and the previous frame.

Drop a `.metal` file into `Shaders/Presets/` (then rebuild) or into
`~/Library/Application Support/SonicVisualZ/Presets/` (View › Open Presets Folder, then relaunch).
Start the file with `// name: My Preset`.

To check presets without opening the app, render them offscreen against the demo groove:

```bash
build/SonicVisualZ.app/Contents/MacOS/SonicVisualZ --snapshot /tmp/snaps --frames 300 --size 1280x720
```

## Layout

- `Sources/SonicVisualZ/Audio` – system audio tap (Core Audio process tap) and FFT analysis
- `Sources/SonicVisualZ/Render` – Metal renderer: preset pass with feedback, bloom, tone mapping
- `Sources/SonicVisualZ/App` – window, menu, keyboard handling, on-screen controls
- `Shaders` – shared shader code, post-processing and the presets

## Releasing

`./release.sh 1.0.0` builds a universal app signed with your Developer ID certificate and zips
it into a disk image and a zip in `dist/`. It also notarizes when a `notarytool` keychain profile named `notary`
exists (see the comment at the top of the script).
