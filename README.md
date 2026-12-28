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
- Live icons, optional app names, fly-in animation
- Tells you when a new version is out, and can install it by itself

## Requirements

macOS 26 or later, on a Mac with Apple silicon or Intel.

## Install

1. From the latest release, download `Skydeck.dmg` for Apple silicon or `Skydeck-Intel.dmg` for Intel.
2. Drag Skydeck into Applications.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings > Privacy & Security** and click **Open Anyway**.

The pinch gesture relies on a private macOS framework, so a system update can break it.

## Updates

Once a day Skydeck asks GitHub whether there is a newer version. As with any visit, GitHub sees your IP address; nothing else is sent. You can turn this off in the settings, where you can also let updates install by themselves. Updates are handled by [Sparkle](https://sparkle-project.org) and must be signed with Skydeck's key.

## Build

You need Xcode. The first build also downloads dmgbuild, which lays out the installer window.

```bash
./build.sh        # Apple silicon
./build.sh intel  # Intel
```

## License

MIT
