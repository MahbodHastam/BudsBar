<p align="center"><img src="docs/icon.png" alt="Buds Bar icon" width="128"></p>

# Buds Bar

One menu bar app to control any earbuds from your Mac.

That is the goal. Today it works with **CMF Buds 2 Plus**, has experimental support for
**Soundcore P40i**, and [you can add yours](#add-your-earbuds).

<img src="docs/preview.png" alt="The Buds Bar panel in dark and light mode" width="780">

The panel shows the controls that your model supports:

- Battery for each bud, and the case when the buds report it
- Noise control: Normal, Transparency, Noise Cancelling (low, mid, high, adaptive)
- Sound Profiles: Standard, Bass, Treble, or your own equalizer
- Ultra Bass (off, 1–5), Low Lag Mode, Spatial Audio, In-ear Detection
- Pair, connect and disconnect without opening Bluetooth settings

## Install

### Homebrew

```sh
brew tap mahbodhastam/budsbar https://github.com/MahbodHastam/BudsBar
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

If your buds are already paired with your Mac, the app finds them. If not, click **Pair Buds** and put the buds in
pairing mode. For CMF Buds 2 Plus, open the case with the buds in it and hold its button for 3 seconds. **Do not
hold it for 10 seconds, which resets the buds.**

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
| CMF Buds 2 Plus (firmware 1.0.1.54) | ✔️ Stable |
| Soundcore P40i | **Experimental.** Battery and noise control only. Not tested on real buds yet. |

If you have an experimental model, please run the [self-test](#development) and open an issue with its
output and your firmware version.

Other models do not work yet, including other Nothing and CMF earbuds. The app recognizes buds by their Bluetooth name.

Releases run on Apple silicon and Intel Macs with macOS 14 or later. The app has been tested on Apple silicon with
macOS 27 only.

## How it works

Buds Bar sends your earbuds the same kind of Bluetooth messages as the maker's phone app. Each model understands
different messages, so each has a driver: the part of the app that knows them. After every change, the app waits for the
buds to confirm it, so the panel shows their real settings. The app never connects to the internet.

For developers: the messages go over a Bluetooth RFCOMM channel, which the app finds by the service UUID in the driver.

Selecting a Sound Profile replaces your current equalizer. To get your own equalizer back, click the selected profile
again. On CMF Buds 2 Plus, Bass and Treble raise that range by 4 dB, because the buds have no such presets.

If the panel cannot reach the settings, close other apps that control the buds, such as the maker's app on your phone.
Some buds accept only one at a time.

## Development

Needs the Xcode Command Line Tools (`xcode-select --install`) with the macOS 26 SDK or later.

```sh
./scripts/build.sh                  # build dist/Buds Bar.app
open "dist/Buds Bar.app"
./scripts/test.sh                   # protocol tests, no hardware
swift scripts/make-icon.swift       # redraw the app icon
```

- `Sources/BudsBar`: the panel and the Bluetooth connection, shared by all models.
- `Sources/BudsProtocol`: the list of possible settings, and a driver for each model.

To test against connected buds, quit the app and run this. It changes each setting that the driver supports,
checks what the buds report, and restores the original settings. Add `--reconnect` to also test disconnecting, which
interrupts audio.

```sh
open -n -W --stdout "$PWD/dist/self-test.log" "dist/Buds Bar.app" --args --self-test
cat dist/self-test.log
```

## Add your earbuds

When you change a setting in the phone app that came with your earbuds, the phone sends them a short Bluetooth message,
a few bytes long. Buds Bar has to send the same bytes. Every brand uses different ones and few publish them, so the
main work is finding out what they are.

**You need:** the earbuds, their phone app, and some Swift.

1. **Find the messages.** Check first whether someone has already documented them for your model. If not, record them
   yourself: an Android phone can save its Bluetooth traffic to a file (Developer options → Bluetooth HCI snoop log),
   which you can open in [Wireshark](https://www.wireshark.org). Change one setting at a time in the phone app and note
   which bytes were sent and what the earbuds answered.
2. **Write a driver.** This is one Swift type that tells Buds Bar the name of your model, which settings it has, and the
   bytes for each one. Put it in `Sources/BudsProtocol/Drivers/<brand>`. [Driver.swift](Sources/BudsProtocol/Driver.swift)
   explains each part, and [CMFBuds2Plus.swift](Sources/BudsProtocol/Drivers/CMF/CMFBuds2Plus.swift) is a complete
   example to follow.
3. **Turn it on.** Add your driver to the `Drivers.all` list in `Driver.swift`. The panel then shows the controls for
   the settings you listed.
4. **Add tests.** Copy some of the answers you recorded into a unit test and check that your driver reads them
   correctly. Others can then check the driver without owning the earbuds. Remove serial numbers and Bluetooth
   addresses first.
5. **Try it on your earbuds.** Run the self-test from [Development](#development), then open a pull request with its
   output and your earbuds' firmware version. If you could not test on real buds, set `isExperimental` in your driver.

## License

[MIT](LICENSE)
