<div align="center">

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset=".github/media/still.webp">
  <img src=".github/media/wake.webp" width="760" alt="Two closed eyes sit in a MacBook's notch. The pointer reaches them, the notch opens into a focus timer, Start is clicked, and it closes again.">
</picture>

# Brim

Brim lives in your MacBook's notch. Point at it and it opens:<br>
your music and lyrics, a volume for each app, a focus timer and your next call.

[**Download for Mac**](../../releases/latest) &nbsp;·&nbsp; [See it on the website](https://brim-site.vercel.app)

Free and open source, for Apple silicon Macs on macOS 26 or later.

</div>

## Your lecture and Spotify, one swipe apart

<img src=".github/media/tabs-lecture.webp" width="49%" alt="A lecture playing in the browser Dia, shown in the open notch. A green bar at the right edge shows that Spotify is there too."> <img src=".github/media/tabs-spotify.webp" width="49%" alt="After a swipe: the song playing in Spotify. A yellow bar at the left edge leads back to the lecture.">

Both share the notch. Swipe with two fingers to switch, and the bar at the edge shows where the other one is. Press play on
one and Brim pauses the other.

## Lyrics, and a volume for each app

<img src=".github/media/lyrics.webp" width="49%" alt="A song playing in the open notch, with its lyrics in place of the title"> <img src=".github/media/sound.webp" width="49%" alt="The Sound page: Dia turned down to 60%, Spotify still at 80%">

Lyrics follow the song in Apple Music, Spotify or your browser. In Sound, turn the lecture down and leave the music where
it is.

## What else it does

- **Keeps your time.** A focus timer, your next meeting with a Join button, and a way to keep your Mac awake.
- **Shows volume and brightness** at the top of the screen instead of over your work.
- **Sleeps.** When nothing is happening, it closes its eyes and stays out of the way.

No account, no tracking, no ads. No notch? Brim draws a small pill at the top of the screen instead.

## Install

1. Download `Brim.dmg` from [Releases](../../releases/latest). **Only download Brim from there:** a copy from anywhere
   else may have been changed.
2. Open it and drag Brim to Applications.
3. Open Brim. macOS blocks it the first time.
4. Open System Settings → Privacy & Security → scroll down → **Open Anyway**. You do this once.

Or install from Terminal, with no warning to click through. Read the script first: it's short.

```bash
curl -fsSLO https://raw.githubusercontent.com/trikeshswamy/Brim/main/install.sh
less install.sh
bash install.sh
```

It checks the download's SHA-256 and that Brim is signed with Brim's own certificate, copies it to Applications and
opens it. No password, no sudo, nothing deleted. Brim isn't notarized by Apple (that costs $99 a year), so either
way you're trusting this repository rather than Apple.

Brim then shows you around. Every answer is in Brim: Settings → Help & Feedback.

## Privacy

Brim keeps what it knows on your Mac. It goes online only for these:

| Where | Why | What is sent |
|---|---|---|
| lrclib.net | Lyrics | Song title, artist, album, length |
| itunes.apple.com | Up Next for Apple Music | Song title and artist |
| github.com | Checking for updates, once a day | Brim's version number |
| Spotify | Only if you connect it | Your Spotify sign-in, kept in your Keychain |

Each permission (Accessibility, Automation, Calendars, Bluetooth, Notifications, Screen & System Audio Recording) is
asked only when you turn on what needs it. Screen & System Audio Recording is asked the first time you turn an app
other than Spotify or Music down in Sound: it changes that app's volume only, and nothing is recorded or saved.

## Help, ideas and bugs

Post on the [feedback board](https://brim-notch.userjot.com). For a bug, paste Settings → About → Copy Diagnostics: it
holds no song titles or names. Never paste passwords or tokens.

**Security problem?** Don't post it publicly: see [SECURITY.md](SECURITY.md).

## Remove

Right-click the island → Quit Brim, then drag Brim from Applications to the Trash. To remove its settings too, run
[`scripts/uninstall-brim.sh`](scripts/uninstall-brim.sh) (try `--dry-run` first).

## Build it yourself

Swift 6, SwiftUI and AppKit, updates by [Sparkle](https://sparkle-project.org). Needs Xcode 26 on an Apple silicon Mac.

```sh
scripts/check.sh        # runs every test and builds "Brim Dev", a copy with its own settings
open "build/Brim Dev.app"
```

Pull requests with bug fixes are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Now Playing by [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause), updates by
[Sparkle](https://sparkle-project.org) (MIT), lyrics from [LRCLIB](https://lrclib.net).

MIT License · © 2026 Trikesh · Not affiliated with Apple or Spotify.
