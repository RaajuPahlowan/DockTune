# DockTune
A personal macOS menu-bar music controller inspired by [Needle](https://github.com/Yvsleyen00941/Needle). Independent implementation; no Needle code copied.

## Requirements
macOS 13+, Xcode 15+ or compatible Swift command line tools. Music or Spotify installed. No API credentials or server.

## Build and run
```sh
./build.sh
open dist/DockTune.app
```
Open `Package.swift` in Xcode to edit the project. For reliable Apple Events permission testing, launch the bundled app built by the script rather than the bare SwiftPM executable. Allow automation for Music/Spotify when prompted; review System Settings > Privacy & Security > Automation if permission is denied. Start playback in either app. The music-note menu bar item controls visibility and left/right placement. Click the chevron to expand and seek.

## Portability
Commit the source, not `.build` or `dist`. Clone your repository on another Mac and run the same build commands. Automation permissions are per Mac. No signing identity is required for a local ad-hoc build.

## Current limitations
This is an unverified MVP authored outside macOS: Swift syntax checked, not compiled against AppKit or tested on a real Mac. Uses AppleScript and polls every two seconds, not universal MediaRemote. Spotify artwork is fetched from its HTTPS artwork URL; Apple Music artwork is best effort. Placement uses the visible screen's bottom corners, not actual Dock gap measurement. No browser/Podcasts integration, auto-hide, launch-at-login or exact multi-monitor Dock tracking yet. Simultaneous playback prefers the previously selected active source. Automation failures are logged to Console; the empty state also appears when playback is unavailable. Do not disable SIP or Gatekeeper.

## Suggested verification
Build on macOS, test Music and Spotify separately, deny and grant Automation, test track changes and seek, test empty state and display changes, then clone and rebuild on another Mac.
