<p align="center"><img src="docs/icon.png" width="128" alt="Skydeck icon"></p>

# Skydeck

An open source launcher for macOS, built for research. It brings back a full-screen grid of apps in the spirit of Launchpad.

Skydeck is an independent project, not affiliated with Apple.

![The Skydeck grid](docs/launcher.png)

<p align="center"><img src="docs/settings.png" width="560" alt="Skydeck settings"></p>

## Features

- Full-screen grid with pages, folders and search
- Select several apps at once, then drag them together
- Drag to rearrange; ⌘Z undoes moves made in the current session
- Open with ⌥Space, a hot corner, a thumb-and-three-fingers pinch or a Dock tile
- Live icons, optional app names, fly-in animation, haptic feedback

## Requirements

macOS 26 or later, on a Mac with Apple silicon.

## Install

1. Download `Skydeck.dmg` from the latest release.
2. Drag Skydeck into Applications.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings > Privacy & Security** and click **Open Anyway**.

The pinch gesture relies on a private macOS framework, so a system update can break it.

## Build

You need Xcode.

```bash
./build.sh
```

## License

MIT
