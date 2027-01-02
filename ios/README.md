# Done for iOS

A [Hotwire Native](https://native.hotwired.dev) app. iOS draws the tab bar and
the navigation; every screen inside them is a page of the Rails app, in a web
view. There is no API and no second copy of any screen — read SKILL.md §4
before adding one.

## Run it

1. Start the Rails app: `bin/dev` from the repository root.
2. Open `ios/Done.xcodeproj` in Xcode, pick a simulator, and press Run.

A debug build talks to `http://localhost:3000`. If your server is on another
port, say so in `ios/Config/Local.xcconfig`, which is not checked in:

```
DONE_HOST = localhost:3005
```

A release build talks to production (`Config/Release.xcconfig`).

Sign in with a seeded account — `bin/rails db:seed` prints them.

## What is where

| File | What it decides |
|---|---|
| `Done/Done.swift` | The server's address, and the five tabs |
| `Done/SceneDelegate.swift` | Tabs when signed in, the sign-in form when not, and when to swap |
| `Done/WebViewController.swift` | The cross that closes a sheet |
| `Done/path-configuration.json` | Which pages are sheets, and which are for somebody signed out |
| `Config/*.xcconfig` | Which server each build talks to |

Anything else about how a screen looks or behaves is in the Rails app.

## Before the App Store

The app builds and runs in the simulator. To ship it, it still needs:

- A signing team set on the Done target, and the bundle id (`site.ansr.done`)
  registered to it
- Sign in with Google, through the system browser rather than the web view —
  until then people who signed up with Google use "Forgot your password?" to
  set one
- Screenshots, a privacy policy address and the App Store listing
