# MacIsland

A free, open source Dynamic Island for the Mac notch, **made for Claude users too**: it always shows how much of
your Claude 5 hour and weekly limits you have used, without opening anything.

![The island showing Claude usage: 5 hours on the left, week on the right](docs/claude.png)

- **Claude usage:** the 5 hour limit left of the notch, the week right of it. A number turns yellow from 80%.
- **Music and video:** artwork, controls and a scrubber.
- **Volume and brightness:** shown on the island in place of the Mac's own pop-ups.
- **Notifications, battery, sound output and a timer.**
- **Lock screen:** the island is there too.
- **Your look:** black by default, with other colours, a pill shape and menu bar styling in Settings.

![Volume on the island](docs/volume.png)

![The open island with music and a timer](docs/music.png)

The pictures show sample data. MacIsland is an independent project. It is not made by, or affiliated with, Anthropic or Apple.

## Set up from scratch

1. Install **Xcode** from the App Store and open it once, so it finishes installing.
2. Open **Terminal**, download the project and go to its folder:

       git clone https://github.com/vaanskii/MacIsland.git
       cd MacIsland

3. Build and start the app (macOS 14 or later):

       ./build.sh run

4. MacIsland shows a small guide for the one permission it needs. On macOS 27.3 or later it is System Settings >
   Privacy & Security > System & App Protection Override: click **+**, choose **MacIsland**, then **Bypass System
   Protections** and **Allow System & App Protection Override**, enter your password and click **Modify Settings**.
   On older versions, turn on MacIsland under Privacy & Security > Accessibility.
   macOS warns that this lets an app control your whole Mac. MacIsland uses it for the volume and brightness keys
   and notification banners only. Without it, the Mac's own pop-ups appear as well.
5. To keep it for good, drag `build/MacIsland.app` into **Applications**, open it from there, and turn
   on **Start at login** in its Settings.

Without a signing certificate in Xcode (Settings > Accounts) the build still works, but macOS asks for the
permission again after each rebuild.

## Use

- The island is black and as high as the notch. Change its colours, shape and text in Settings > Look.
- The island shows your Claude usage: the 5 hour limit left of the notch, the week right of it. Settings > Claude moves it or turns it off.
- Move the pointer onto the notch to open the island.
- Press Control-Command-Q to lock the Mac and see the island there.
- The capsule icon in the menu bar has Settings and Quit.

## What needs the permission

| Works without it | Needs it |
| --- | --- |
| Music, volume display, battery, timer, lock screen, top bar | Brightness, replacing the system pop-ups, notifications |

## Limits

- It uses private macOS interfaces for the lock screen, music and brightness. A macOS update can break
  them, and the app cannot go on the App Store.
- The lock screen island shows when you lock the Mac, not on the login screen after a restart.
- Notifications are copied from the banners macOS shows, so the original banner still appears too.
- Tested on one Mac so far: a MacBook Pro with M4 Pro on macOS 27.3.1.
- Claude usage needs Claude Code installed and signed in on this Mac. Every 5 minutes the app runs
  `claude -p /usage`, which uses no tokens, and reads only the usage entry Claude Code saves in `~/.claude.json`.
  A Claude Code update can change that entry; the numbers then fade and Settings > Claude says so.
- It cannot hide or move other apps' menu bar icons.

## Files

- `Sources/MacIsland/IslandModel.swift` decides what to show; `IslandView.swift` draws it.
- `IslandWindows.swift` handles the pointer and the lock screen; `SkyLight.swift` is the private lock screen part.
- `TopBar.swift` is the menu bar styling. `Notifications.swift` and `MediaKeys.swift` need the permission.
- `AccessGuide.swift` is the permission guide.
- `ClaudeUsage.swift` fetches and draws the Claude usage.
- `Bridge/nowplaying.m` reads the current track. It runs inside `/usr/bin/perl`, because macOS only answers
  Apple-signed programs.
- Log: `~/Library/Logs/MacIsland.log`. It never contains message text or track names.
- `build/MacIsland.app/Contents/MacOS/MacIsland --snapshot <folder>` draws every state to PNG files.

## Credits

The lock screen part follows the approach of [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow).

## License

[MIT](LICENSE)
