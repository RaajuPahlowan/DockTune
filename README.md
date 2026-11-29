# DockTune

A lightweight, native macOS music controller. DockTune displays your currently playing music in a compact floating player near the Dock, without adding a regular Dock icon.

Built for personal use with Swift, SwiftUI, AppKit, and AppleScript. No backend, API keys, subscription, or third-party Swift packages are required.

## Features

- Apple Music and Spotify integration
- Current song title, artist, album artwork, and playback status
- Play/pause, previous track, next track, and progress seeking
- Compact and expanded player layouts
- Menu bar controls to show or hide the player, change its position, or quit
- Left or right bottom-corner placement
- Native light and dark appearance

## Requirements

- macOS 13 (Ventura) or later
- Xcode 15 or later, or compatible Xcode Command Line Tools (Swift 5.9+)
- Git
- Apple Music or Spotify installed

## Installation on a new Mac

### 1. Install the development tools

Open Terminal and run:

```bash
xcode-select --install
```

If the tools are already installed, skip this step. Verify your setup:

```bash
swift --version
git --version
```

### 2. Clone the repository

```bash
git clone https://github.com/YOUR_USERNAME/DockTune.git
cd DockTune
```

Replace `YOUR_USERNAME` with the GitHub account that owns the repository. If your repository is private, authenticate with GitHub first.

### 3. Build the application

```bash
chmod +x build.sh
./build.sh
```

The build script compiles the release executable, creates the application bundle, and applies local ad-hoc code signing. A paid Apple Developer account is not required for this local build.

The generated application is located at `dist/DockTune.app`.

### 4. Launch DockTune

```bash
open dist/DockTune.app
```

Start playing a song in Apple Music or Spotify. Allow DockTune to control the music application if macOS displays an Automation permission prompt.

If needed, review permissions under **System Settings > Privacy & Security > Automation**. Permissions must be granted separately on each Mac.

### 5. (Optional) Install in Applications

Quit DockTune, then copy the built application to your personal Applications folder:

```bash
mkdir -p "$HOME/Applications"
ditto dist/DockTune.app "$HOME/Applications/DockTune.app"
open "$HOME/Applications/DockTune.app"
```

You can now launch DockTune from Finder or Spotlight. Recheck Automation permissions if macOS prompts again.

## Usage

1. Open Apple Music or Spotify and start playback.
2. DockTune displays track information in its floating player.
3. Click play/pause to control playback.
4. Click the chevron to expand the player and access seeking and track navigation.
5. Use the music-note icon in the macOS menu bar to show/hide the player, change its placement, or quit.

## Development

Open the Swift package in Xcode:

```bash
open Package.swift
```

For Automation permission testing, use the bundled application produced by `build.sh` rather than the bare SwiftPM executable.

```text
DockTune/
├── Sources/
│   └── DockTune/
│       └── DockTune.swift
├── Package.swift
├── Info.plist
├── build.sh
├── .gitignore
└── README.md
```

| Component | Responsibility |
| --- | --- |
| SwiftUI | Player interface and controls |
| AppKit | Floating panel and menu bar integration |
| AppleScript | Media metadata and playback commands |
| Swift Package Manager | Build and project configuration |

## Updating an existing installation

Quit DockTune from its menu bar menu before rebuilding. From the cloned repository:

```bash
git pull
./build.sh
open dist/DockTune.app
```

If you previously installed it in your Applications folder, repeat the optional installation step to replace that copy. Avoid running both copies at once.


## Current limitations

- Supports Apple Music and Spotify only; browser and podcast playback are not yet supported.
- Media information is refreshed approximately every two seconds.
- Spotify artwork requires an internet connection; Apple Music artwork is best effort.
- Placement uses screen corners rather than measuring the precise Dock gap.
- If both supported music apps are playing, the previously selected active source is preferred.
- Automatic hiding, launch at login, and exact multi-monitor Dock tracking are not yet implemented.

The initial version has been reported working on the author's Mac. Compatibility across other Macs and macOS versions has not been independently verified.

## Roadmap

- [ ] Precise Dock-aware positioning
- [ ] Universal Now Playing integration
- [ ] Artwork-based dynamic colors
- [ ] Improved animations and transitions
- [ ] Automatic hiding when idle
- [ ] Launch at login
- [ ] Improved multi-monitor support
- [ ] Custom themes and player sizes
- [ ] Application icon and packaged releases

## GitHub portability

Keep the source code and build configuration in Git. Generated `.build/`, `.swiftpm/`, and `dist/` directories are excluded by `.gitignore`. Each Mac builds its own local application and grants its own Automation permissions.

## Acknowledgements

DockTune is an independent implementation and is not affiliated with Apple, or Spotify.
