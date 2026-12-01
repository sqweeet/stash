<p align="center">
  <img src="docs/icon.png" width="128" alt="Stash app icon">
</p>

<h1 align="center">Stash</h1>

<p align="center">
  <b>A floating shelf for your drags.</b><br>
  Shake a file, drop it, take it anywhere. Native macOS, free, open source, zero permissions.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="SwiftUI + Liquid Glass" src="https://img.shields.io/badge/SwiftUI-Liquid%20Glass-0A84FF">
  <img alt="No permissions" src="https://img.shields.io/badge/permissions-none-2ea44f">
  <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-blue">
</p>

<p align="center">
  <img src="docs/hero.png" alt="Stash shelves: a single screenshot, a stack of three files, an empty shelf ready for a drop, and an expanded grid" width="900">
</p>

---

You take a screenshot, the thumbnail is about to slide away, and the app you need is two Spaces over.
Instead of saving it and digging it out of Finder later: **grab it, give the mouse a quick shake, drop it on the shelf that pops up under the cursor.**
The shelf floats above every window until you drag the files out wherever they belong.

Apps like Dropover and Yoink nail this workflow. Stash is a small, free, open-source take on it — built with SwiftUI, AppKit and Liquid Glass.

## Features

- **Shake to summon** — shake the cursor while dragging anything and a shelf appears right under it. Left-right, up-down, diagonal, even circles. Three strengths.
- **Drop anything** — files and folders, screenshot thumbnails, photos from Photos, images, links and text from the browser (saved as `.png`, `.webloc`, `.txt`). File promises are fulfilled into Stash's cache.
- **Take it anywhere** — drag the whole stack into any app, or expand the shelf and drag single files or a selection. Finder move/copy rules apply; drop on the Trash to delete.
- **Cleans up after itself** — a shelf you summoned but didn't use closes on its own; a shelf closes when it's emptied.
- **Quick actions** — Quick Look, Share, AirDrop, copy, paste into a shelf, compress to ZIP, save a copy to Downloads, move to a folder.
- **As many shelves as you like**, on every Space and over full-screen apps.
- **Hotkey and menu bar** — <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd> opens a shelf under the cursor (rebindable); drop files on the menu bar icon to start a shelf there.
- **Feels native** — Liquid Glass, springy entrance and drop animations, a fanned stack that spreads on hover, scrolling file names.
- **Zero permissions** — no Accessibility, no Input Monitoring, no network access.

## Install

You need **macOS 14 or later** (the Liquid Glass look kicks in on macOS 26+).

### Download

Grab `Stash-<version>.dmg` from [Releases](https://github.com/sqweeet/stash/releases/latest), open it and drag Stash into Applications.

Stash isn't notarized yet (that takes a paid Apple Developer account), so on first launch macOS says it can't verify the developer.
Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** — once.

### Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/sqweeet/stash.git
cd stash
./scripts/build.sh --install
```

This builds a release binary, wraps it into `Stash.app`, signs it ad hoc, copies it to `/Applications` and launches it.
Leave out `--install` to just get `build/Stash.app`.

## Usage

| Do this | Get this |
| --- | --- |
| Drag a file and shake the mouse | A shelf pops up under the cursor |
| Drop files on a shelf or on the menu bar icon | They wait there, above every app |
| Drag the stack out | All files go to the target app |
| Click the pill at the bottom of a shelf | It expands into a grid of files |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd> | New empty shelf under the cursor |

With a shelf focused: <kbd>Space</kbd> Quick Look · <kbd>⌘C</kbd> copy · <kbd>⌘V</kbd> paste · <kbd>⌘A</kbd> select all · <kbd>⌫</kbd> remove · <kbd>↩</kbd> open · <kbd>⌘W</kbd> close · <kbd>Esc</kbd> collapse.

Settings live in the menu bar icon → **Settings…**: shake strength, what happens after a drag-out, auto-close, the hotkey and launch at login.

## How it works

**Shake detection without permissions.** Stash only listens for global mouse-down and mouse-up, which macOS allows without Accessibility access.
While the button is held it samples the cursor at 90 Hz and watches the change count of the system drag pasteboard: when it changes, a drag session is live.
A direction-agnostic detector then counts fast turn-arounds (more than 120°) of long-enough strokes inside a time window.
Slow swings reset the count, so hunting around for a drop target doesn't open shelves by accident.

**The shelf** is a borderless, non-activating `NSPanel` at floating level that joins every Space.
It can take drops and keyboard focus without pulling focus away from the app you're working in.
The UI is SwiftUI with `glassEffect` on macOS 26 (an `NSVisualEffectView` before that); AppKit drag sources handle multi-file drags.

**Getting files in** goes through file URLs first, then `NSFilePromiseReceiver`, then raw image data, web links and text.
Files that live in temporary folders, such as screenshot thumbnails, are cloned into `~/Library/Caches/Stash` (instant on APFS) so they can't vanish while they sit on a shelf.

**The icon** is a real Icon Composer document, `Resources/AppIcon.icon`: two SVG layers in two glass groups, with a white background in light mode and black in dark.
`scripts/MakeIcon.swift` generates it. If [Icon Composer](https://developer.apple.com/icon-composer/) is installed, its `ictool` renders the actual Liquid Glass images for the preview below and the glass glyph of the static `.icns`, which sits on a clean black tile (a frozen rim light just looks like a border); with full Xcode, `build.sh` also compiles the `.icon` with `actool`.

<p align="center">
  <img src="docs/appearances.png" alt="The app icon in Default, Dark, Clear and Tinted appearances" width="640">
</p>

## Project layout

```
Sources/Stash/
  App.swift                 entry point and app delegate
  DragShakeMonitor.swift    drag-session tracking and the shake detector
  ShelfManager.swift        all open shelves
  ShelfController.swift     one shelf: window, drop in, drag out, actions, menus
  ShelfPanel.swift          the floating panel and drop destination
  ShelfViews.swift          SwiftUI views and animations
  InteractiveRegion.swift   AppKit hover, click, context menu and drag source
  Ingest.swift              pasteboard to files: promises, images, links, text
  FileActions.swift         open, reveal, share, ZIP, copy
  StatusBarController.swift menu bar item
  SettingsView.swift        settings window and hotkey recorder
  HotKeyCenter.swift        global hotkey (Carbon, no permissions)
scripts/
  build.sh                  build, bundle, sign, optionally install
  make_dmg.sh               release DMG with a styled install window
  MakeDMGBackground.swift   that window's background
  MakeIcon.swift            icon pipeline (.icon, .icns, previews)
Resources/
  Info.plist  AppIcon.icon  AppIcon.icns
```

Handy while hacking:

```bash
build/Stash.app/Contents/MacOS/Stash --demo file1 file2 file3     # every shelf state side by side
log stream --predicate 'subsystem == "app.stash.shelf"'          # watch drags and shakes
./scripts/build.sh --icons                                       # regenerate the icon
./scripts/make_dmg.sh                                            # build/Stash-<version>.dmg
```

## Roadmap

- [ ] Keep shelves across restarts
- [ ] Per-app exclusions for the shake gesture
- [ ] Notarized release builds and a Homebrew cask
- [ ] Custom shelf actions

## Contributing

Issues and pull requests are welcome. The spirit of the project: native, small, and no permissions.

## License

[MIT](LICENSE)
