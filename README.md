# Faaa

A tiny macOS menu bar app: press a key combo you choose, anywhere, and your Mac plays a sound (by default, *Faaa*).

- Works in every app, with no Accessibility permission needed
- Menu bar menu shows whether it's live, lets you pause it, change the combo, and pick a different sound
- Universal app (Apple Silicon + Intel), macOS 14 Sonoma or later

## Install

### Download (easiest)

1. Download **[Faaa.zip](https://github.com/GalMoussan/faaaa/releases/latest/download/Faaa.zip)** from the [latest release](https://github.com/GalMoussan/faaaa/releases/latest).
2. Unzip it and drag **Faaa.app** into **Applications**.
3. Open it. macOS will block it because the app isn't signed with a paid Apple Developer ID.
4. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Faaa.

Or, from Terminal, remove the download quarantine instead of steps 3–4:

```sh
xattr -dr com.apple.quarantine /Applications/Faaa.app
```

The same steps work for a `Faaa.zip` someone sent you directly.

### From source

Requires the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/GalMoussan/faaaa.git
cd faaaa
./build.sh install
```

This builds the app, moves it to `/Applications/Faaa.app`, and launches it. Run the same command again to update after pulling changes. Apps you build yourself aren't quarantined, so there's no security prompt.

## Use

### Choose your combo

On first launch a **Choose your Faaa combo** window appears. Click it, then press the key or combo you want (for example `⌃⌥F` or `F19`). Press **Esc** to cancel.

Tips:

- Prefer combos with `⌃`/`⌥`/`⌘` or spare function keys. A plain letter would play the sound instead of typing that letter, everywhere.
- If macOS or another app already uses the combo, Faaa tells you and you can pick another. macOS also rejects some combos that use only `⌥` or `⌥⇧`.

### The menu bar menu

Click the speaker icon labelled **Faaa** in the menu bar:

| Item | What it does |
|---|---|
| **● Live — press ⌃⌥F** | Status. Green: your combo plays the sound. Orange: paused. Red: no combo set. |
| **Play …** | Plays the current sound once. |
| **Sound ▸** | Pick the sound, add new ones, or open the sounds folder. |
| **Pause / Resume** | Turn the combo off or on. Remembered across restarts. |
| **Change Combo…** | Record a new combo. |
| **Open at Login** | Start Faaa automatically when you log in. |
| **Quit Faaa** | Quit. With Faaa not running, the combo does nothing. |

The icon itself also shows the state: a speaker with waves when live, a crossed-out speaker when paused or no combo is set.

**Can't see the icon?** If your menu bar is full (common on MacBooks with a notch), macOS hides extra icons behind the **«** button. Click **«** to reveal them, and hold `⌘` while dragging the Faaa icon to keep it visible. You can also open **Faaa.app** again while it's running: its menu pops up at your mouse pointer.

### Custom sounds

Open **Sound ▸ Add Sound File…** and pick one or more audio files (wav, mp3, m4a, aiff, …). Each file is copied into `~/Library/Application Support/Faaa/Sounds`, so it keeps working even if the original moves. The last file you add becomes the current sound.

Choose any sound in the **Sound** menu to switch to it (it plays once as a preview). **Faaa (built-in)** is always there. To rename or remove sounds, use **Sound ▸ Show Sounds Folder** and edit the files in Finder. The menu picks up the changes. If you delete the sound that's in use, Faaa switches back to the built-in sound.

## Build options

```sh
./build.sh            # build Faaa.app and a shareable Faaa.zip in this folder
./build.sh install    # build, then move Faaa.app into /Applications and relaunch it
SOUND=/path/to/other.wav ./build.sh   # use a different built-in sound
```

`Faaa.zip` is what you send to friends or attach to a GitHub release (see [Download](#download-easiest)).

## Uninstall

1. In the Faaa menu, turn off **Open at Login** (if on), then **Quit Faaa**.
2. Remove the app, its sounds, and its settings:

```sh
rm -rf /Applications/Faaa.app "$HOME/Library/Application Support/Faaa"
defaults delete com.galmoussan.faaa
```
