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
| `Done/Notifications.swift` | Asking for notifications, and where a tapped one goes |
| `Done/path-configuration.json` | Which pages are sheets, and which are for somebody signed out |
| `Config/*.xcconfig` | Which server each build talks to, and who signs it |
| `Config/Done.entitlements` | That the app may receive notifications |

Anything else about how a screen looks or behaves is in the Rails app.

## Put it on a phone

Say who signs the app in `ios/Config/Signing.xcconfig`, which is not checked
in. The team id is in the Apple Developer account, or in Xcode under
Settings → Accounts.

```
DEVELOPMENT_TEAM = ABCDE12345
```

Then pick your phone in Xcode and press Run. To reach production from the
phone, choose the Release configuration (Product → Scheme → Edit Scheme → Run):
a debug build looks for the server on `localhost`, which on a phone is the
phone.

**A free Apple team cannot sign for notifications.** Xcode refuses the build.
Such a team adds one more line, and gets the same app without them:

```
DONE_ENTITLEMENTS[sdk=iphoneos*] =
```

## Notifications

The app asks to send notifications once somebody is signed in, and hears of a
task that lands on their list: an agent finished or needs them, or a colleague
gave them something. Tapping one opens the list.

The server sends them, and only once it has Apple's key — see "Notifications"
in the [README](../README.md). The app's half is small: it leaves its push
token in a cookie named `push_device`, and Rails reads it from the next page
the web view asks for. There is nothing to post and no endpoint to keep.

To see one in the simulator without Apple, save this as `push.json` and send it:

```json
{ "aps": { "alert": { "title": "Claude needs you: Fix the navbar", "body": "It wants to run the tests." }, "sound": "default" }, "path": "/dashboard" }
```

```bash
xcrun simctl push booted site.ansr.done push.json
```

## Before the App Store

The app builds and runs in the simulator. To ship it, it still needs:

- A paid Apple Developer team in `Config/Signing.xcconfig`, with the bundle id
  (`site.ansr.done`) registered to it, and its push key in the server's
  credentials
- Sign in with Google, through the system browser rather than the web view —
  until then people who signed up with Google use "Forgot your password?" to
  set one
- Screenshots, a privacy policy address and the App Store listing
