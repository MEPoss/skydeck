<p align="center"><img src="docs/icon.png" width="128" alt="Skydeck icon"></p>

# Skydeck

An open source launcher for macOS, built for research. It brings back a full-screen grid of apps in the spirit of Launchpad.

Skydeck is an independent project, not affiliated with Apple.

![The Skydeck grid](docs/launcher.png)

<p align="center"><img src="docs/settings.png" width="560" alt="Skydeck settings"></p>

<p align="center"><img src="docs/icons.png" width="560" alt="The nine icons: Skydeck, Pathfinder, Meda, Pantry, Lexi and four Launchpad icons from OS X 10.7 to macOS 15"></p>

## Features

- Full screen or in a window, with folders and search
- Choose the columns and rows, pages or one long scroll, your own order or by name: the grid changes behind the settings as you go
- Select several apps at once, then drag them together
- Drag to rearrange; ⌘Z undoes moves made in the current session
- Open with ⌥Space, a hot corner, a thumb-and-three-fingers pinch or a Dock tile
- Right-click the Dock tile to open an app without the launcher: all apps, folders only or the last ones opened
- Nine icons for the Dock tile, four of them from the Launchpad of the past, with the systems they come from
- Live icons, optional app names, fly-in animation
- A full-screen intro with sound the first time you open it
- Tells you when a new version is out, and can install it by itself

## Requirements

macOS 26 or later, on a Mac with Apple silicon or Intel.

## Install

1. From the latest release, download `Skydeck.dmg` for Apple silicon or `Skydeck-Intel.dmg` for Intel.
2. Drag Skydeck into Applications.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings > Privacy & Security** and click **Open Anyway**.

The pinch gesture, the Dock shown over the launcher and the icons in the Dock menu rely on private macOS functions, so a system update can break them.

## Updates

Once a day Skydeck asks GitHub whether there is a newer version. As with any visit, GitHub sees your IP address; nothing else is sent. You can turn this off in the settings, where you can also let updates install by themselves. Updates are handled by [Sparkle](https://sparkle-project.org) and must be signed with Skydeck's key.

## Build

You need Xcode. The first build also downloads dmgbuild, which lays out the installer window.

```bash
./build.sh        # Apple silicon
./build.sh intel  # Intel
```

## License

MIT, except the four Launchpad icons (`Resources/icon-Launchpad *.png`): they are © Apple Inc., included as a tribute and not covered by this license.
