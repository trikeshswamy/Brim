# CLAUDE.md

Brim is a macOS notch app (Swift 6, SwiftUI and AppKit). Read [CONTRIBUTING.md](CONTRIBUTING.md) for the code layout.
If a local `DEVELOPER.md` exists, read it too.

## Verify before calling anything done

```sh
scripts/check.sh                   # all unit tests, then builds "Brim Dev"
BRIM_SIGN=adhoc scripts/check.sh   # same, without the Apple Development identity
```

- It must end with `All checks passed`. If it fails, fix the cause and run it again.
- Needs Xcode 26 on an Apple silicon Mac. It quits a running Brim Dev and replaces its build. The daily Brim is not touched.
- Where it can't run (Linux, cloud sessions), say the change is **not verified** and list what needs checking.
- A change to what's on screen also needs a try in Brim Dev (`scripts/try-dev.sh`). Say what you saw, or that you didn't try it.
- A bug fix needs a test that fails without the fix, when the logic can be tested.

## Code rules

- `BrimFeatures` never imports `BrimSystem`.
- No network calls beyond the ones listed in the README's Privacy table.
- No code copied from GPL projects (Brim is MIT).
- One change per pull request: say what happened before and what happens after.

## What an agent may do

**Without asking:** read, research, draft, run tests and builds, commit to a branch, open a pull request.

**Ask first:** merge or push to `main`, release (`scripts/release.sh`), replace the daily Brim
(`scripts/install-daily.sh`), delete files or branches, send or post anything else, spend money.

**Never:** force-push, or commit secrets or signing files.

For work likely to take more than a day, agree a short plan first: problem, "done" test, what's out.
