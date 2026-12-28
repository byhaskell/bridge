<p align="center">
  <img src="site/icon.png" width="96" height="96" alt="" />
</p>

<h1 align="center">Bridge</h1>

<p align="center">
  Manage the files on an Android phone from a Mac, over a USB cable.
</p>

<p align="center">
  <a href="https://github.com/byhaskell/bridge/actions/workflows/ci.yml"><img src="https://github.com/byhaskell/bridge/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/byhaskell/bridge/actions/workflows/security.yml"><img src="https://github.com/byhaskell/bridge/actions/workflows/security.yml/badge.svg" alt="Security" /></a>
</p>

<p align="center">
  <a href="https://byhaskell.github.io/bridge/"><b>Website</b></a> ·
  <a href="#install">Install</a> ·
  <a href="https://byhaskell.github.io/bridge/uk/">Українською</a>
</p>

![The Bridge window: a closed bridge between a laptop and a phone over a teal header with the phone model, and below it a list of folders and files with buttons to copy, rename and delete](site/screenshot.png)

Finder can't open Android phones: it doesn't support MTP, the protocol they use to transfer files. Bridge does. Nothing is installed on the phone, and developer mode isn't needed.

> The interface is in English and Ukrainian and follows the language of macOS. To change it, click a flag at the top right of the window.

## Why use it

- **It tells you why files aren't visible.** The indicator at the top recognises USB tethering, charging only, access not granted, photo transfer mode and a phone used by another app, and lists the steps to fix each.
- **Copying both ways**, files and whole folders, with buttons or by dragging to and from Finder.
- **New folder, rename, delete.** Deleting asks first: phones have no trash for files deleted over USB.
- **Careful with your files.** Bridge asks before replacing, deletes the old file only after the new one is fully written, and leaves no partial files after a cancelled copy.
- **No network, no dependencies.** The app talks only to the phone, through Apple's own USB framework.

![The Bridge window with a raised drawbridge over an amber header: the phone is connected as a USB modem, followed by four steps to switch it to file transfer](site/hint.png)

## Phones

Tested on a Samsung Galaxy A07s (SM-A077F), about 38 MB/s to the phone and 34 MB/s from it. Other Android phones that support MTP should work but haven't been tested. iPhones aren't supported.

## Install

You need a Mac with Apple Silicon and macOS 14 or later.

1. Download [Bridge-mac-arm64.dmg](https://github.com/byhaskell/bridge/releases/latest/download/Bridge-mac-arm64.dmg), open it and drag Bridge into Applications.
2. Open Bridge. macOS blocks it the first time, because the app isn't notarized by Apple: click "Done".
3. Go to System Settings → Privacy & Security, scroll down and click "Open Anyway".

To check that the file was built by this repository's release workflow:

```sh
gh attestation verify Bridge-mac-arm64.dmg --repo byhaskell/bridge
```

## First connection

1. Open Bridge, connect the phone straight to the Mac and unlock it.
2. If the phone asks about access to its data, tap "Allow".
3. If the indicator isn't green, follow the steps in the window. Usually you tap the USB notification on the phone and choose "File transfer" ("File transfer / Android Auto" on Samsung).

## Development

You need the Command Line Tools (`xcode-select --install`); full Xcode isn't needed.

| Command | What it does |
|---|---|
| `scripts/test.sh` | runs the tests against a simulated phone |
| `scripts/build-app.sh` | builds `build/Bridge.app` |
| `scripts/build-dmg.sh` | builds the app and `build/Bridge-mac-arm64.dmg` |
| `swift run --build-system native PhoneCheck` | shows the mode and storage of the connected phone |
| `swift run --build-system native PhoneCheck --write` | checks every operation on the phone inside a `USB-Mobile-Test` folder, then removes it |

Quit Bridge before running `PhoneCheck`: a phone accepts one connection at a time.

- `Sources/USBMobileCore`: MTP, USB, connection state, copying.
- `Sources/USBMobile`: the AppKit window.

## License

[MIT](LICENSE)
