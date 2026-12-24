<p align="center"><img src="docs/icon.png" alt="Buds Bar icon" width="128"></p>

# Buds Bar

The Nothing X settings you reach for, in the macOS menu bar. Built for **CMF Buds 2 Plus**.

<img src="docs/preview.png" alt="The Buds Bar panel in dark and light mode" width="780">

- Battery for each bud, and the case when the buds report it
- Noise control: Normal, Transparency, Noise Cancelling (low, mid, high, adaptive)
- Sound Profiles: Standard, Bass, Treble, or your own equalizer
- Ultra Bass (off, 1–5), Low Lag Mode, Spatial Audio, In-ear Detection
- Pair, connect and disconnect without opening Bluetooth settings

The panel follows your light or dark appearance and accent color. It uses Liquid Glass on macOS 26 and
later, and a flat look on macOS 14 and 15.

## Install

### Homebrew

```sh
brew tap mahbodhastam/budsbar https://github.com/MahbodHastam/CMFBudsBar
brew install --cask mahbodhastam/budsbar/buds-bar
```

Then open **Buds Bar** from Applications and follow steps 3 and 4 below. Update with
`brew upgrade --cask buds-bar`, remove with `brew uninstall --cask buds-bar`.

### Download

1. Download `Buds-Bar-<version>.zip` from the [latest release](../../releases/latest) and open it to unzip.
2. Move **Buds Bar** to your Applications folder and open it.
3. macOS blocks it the first time, because the app is not notarized by Apple. If you trust this project, open
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. On macOS 14, you can instead
   Control-click the app and choose **Open**.
4. Allow Bluetooth access when macOS asks. The earbuds icon appears in the menu bar.

If your buds are already paired with your Mac, the app finds them. If not, click **Pair Buds**, open the case with
the buds in it, and hold its button for 3 seconds. **Do not hold it for 10 seconds, which resets the buds.**

To check the download, get the `.sha256` file from the same release and run this in the folder with both files:

```sh
shasum -a 256 -c Buds-Bar-*.zip.sha256
```

**Open at login:** add the app in System Settings → General → Login Items.

**Update:** quit the app, then replace it with the new version. macOS may ask for Bluetooth access again.

**Coming from CMF Buds Bar:** this app had that name up to version 1.0.0. With Homebrew, run `brew update` and
`brew upgrade --cask buds-bar`. Otherwise quit the old app, move it to the Trash and install Buds Bar. Your settings
carry over the first time you open it. macOS asks for Bluetooth access again, and if you had the old app open at
login, add the new one.

**Remove:** quit the app and move it to the Trash. Your buds stay paired.

## Supported devices

| Model | Status |
|---|---|
| CMF Buds 2 Plus (firmware 1.0.1.54) | Every setting written and read back. |
| Other Nothing and CMF earbuds | Not supported. The app looks for the name "CMF Buds 2 Plus" |

Releases run on Apple silicon and Intel Macs with macOS 14 or later. The app has been tested on Apple silicon with
macOS 27 only.

## How it works

The buds expose a Bluetooth RFCOMM service, `AEAC4A03-DFF5-498F-843A-34487CF133EB`, which the app finds through
SDP. No driver or kernel extension is involved, and the app makes no network connections. After each change it
waits for the buds to confirm the new value, so the panel shows what the buds report.

The buds have no bass or treble preset, so those two Sound Profiles write a +4 dB boost to the custom equalizer
curve. The app remembers the equalizer from before you selected a profile, and clicking the selected profile again
brings it back.

Another app that controls the buds can keep this one from reaching the settings.

## Development

Needs the Xcode Command Line Tools (`xcode-select --install`) with the macOS 26 SDK or later.

```sh
./scripts/build.sh                  # build dist/Buds Bar.app
open "dist/Buds Bar.app"
./scripts/test.sh                   # protocol tests, no hardware
swift scripts/make-icon.swift       # redraw the app icon
```

`Sources/BudsProtocol` has the message format and commands. `Sources/BudsBar` has the Bluetooth connection and
the panel.

To test against connected buds, quit the app and run this. It changes each setting, checks what the buds report,
and restores the original settings. Add `--reconnect` to also test disconnecting, which interrupts audio.

```sh
open -n -W --stdout "$PWD/dist/self-test.log" "dist/Buds Bar.app" --args --self-test
cat dist/self-test.log
```

## License

[MIT](LICENSE)
