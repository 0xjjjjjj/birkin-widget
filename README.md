# Birkin

A 3D Birkin that floats on your Mac desktop. Toss files in it.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/isabellereks/birkin-widget/main/install.sh | bash
```

Needs macOS 13 Ventura or later. It keeps itself up to date.

On Windows? There's a beta: see [Windows](#windows-beta) below.

## Use

- **Click** to take it out of its dust bag, then to open and close it
- **Drag files** onto it to put them in
- **Drag or throw** it around
- **Scroll** or use the **arrow keys** to turn it
- **Shift-scroll** to tilt it. Press **0** with the bag focused to reset the view. The Birkin also returns to its usual angle after six seconds of inactivity.
- **Pinch** or ⌥-scroll to resize
- **Double-click** or **right-click** for colours, leathers, hardware and settings
- **Double-click a colour** to tune its hue and intensity

## FAQ

<details>
<summary><b>I've never used Terminal. How do I install it?</b></summary>
<br>

1. Press <kbd>⌘</kbd> <kbd>Space</kbd>, type **Terminal** and press <kbd>Return</kbd>.
2. Copy the install line above, paste it into the Terminal window and press <kbd>Return</kbd>.
3. When it says **Installed**, the bag appears on your desktop and a small bag icon appears in your menu bar.

You can close Terminal now. You won't need it again.
</details>

<details>
<summary><b>I can't find the bag.</b></summary>
<br>

Click the bag icon in your menu bar and choose **Bring here**. If your menu bar is too full to show the icon, right-click the bag itself instead.
</details>

<details>
<summary><b>How do I change how it looks?</b></summary>
<br>

Double-click or right-click the bag, or click the menu bar icon. Choose the bag, size, keychain, colour, leather, hardware and stitching. Double-click a colour to adjust its hue and intensity.
</details>

<details>
<summary><b>Can I have more than one bag?</b></summary>
<br>

Yes. Open the settings and click **Duplicate**. The new bag starts as a copy, then keeps its own look, place on screen and files. To remove it, open its settings and click **Put away**. Anything inside goes back where it came from.
</details>

<details>
<summary><b>Where do my files go? Are they safe?</b></summary>
<br>

They stay on your Mac. Files you drop in are moved to `~/Library/Application Support/Birkin`, and nothing is uploaded. **Empty bag** in the settings puts everything back where it came from.
</details>

<details>
<summary><b>How do I open it when my Mac starts?</b></summary>
<br>

Open the settings and turn on **Open at login**.
</details>

<details>
<summary><b>How do I update it?</b></summary>
<br>

You don't need to. It checks for updates by itself. To check now, open the settings and click **Check for Updates**. Every update is signed, so it only installs genuine Birkin releases.
</details>

<details>
<summary><b>How do I quit or uninstall it?</b></summary>
<br>

To quit, open the settings and click **Quit** (the power button). To uninstall, empty the bag, quit, then drag **Birkin** from your Applications folder to the Bin.
</details>

<details>
<summary><b>It says "Birkin can't be opened", or it won't start.</b></summary>
<br>

Run the install line again. It replaces the app with a fresh copy and keeps your files and settings. If that doesn't help, [open an issue](https://github.com/isabellereks/birkin-widget/issues).
</details>

## Windows (beta)

A simpler version for Windows 10 and 11, without keychains or the dust bag for now.

1. Go to [Releases](https://github.com/isabellereks/birkin-widget/releases) and open the newest one labelled **Pre-release** and **Windows**.
2. Download **Birkin-Setup-[version].exe** and open it.
3. Windows may say it protected your PC, because the installer isn't signed yet. Click **More info**, then **Run anyway**.

Drag the bag around, drop files on it, and double-click it to open the folder they're kept in. Right-click the bag, or click its icon next to the clock, to change how it looks or take files out.

Found a problem? [Open an issue](https://github.com/isabellereks/birkin-widget/issues) with your Windows version and, if you can, a screenshot.

## Build

```sh
./scripts/build-app.sh
```

For Windows (needs Node and Rust): `cd windows && npm install && npx tauri build`. The bag models are exported from the Mac app with `windows/scripts/export-models.sh`.

## License

MIT
