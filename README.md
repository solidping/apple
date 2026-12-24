# SolidPing for Apple platforms

The SolidPing app for iPhone, iPad and Apple Watch: the dashboard of your server, push alerts and status widgets.

- **Dashboard**: the web app of your SolidPing server, solidping.io or your own, in a web view. The app's settings are in its menu.
- **Alerts**: native notifications, end-to-end encrypted between your server and the phone.
- **Widgets**: checks down and open incidents, on the home screen and the lock screen.
- **Apple Watch**: the status, the open incidents and complications. It signs in from the iPhone.

One Swift package, `SolidPingKit`, holds the code the iPhone and watch apps share.

## Build

Needs Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
```

```bash
open SolidPing.xcodeproj
```

The package tests run without Xcode: `swift test --package-path Packages/SolidPingKit`.

## How alerts reach the phone

1. The app creates a key pair and registers a `webpush` contact on your server, like a browser does.
2. The server encrypts each alert for that key and posts it to the relay on solidping.io.
3. The relay hands the ciphertext to Apple. It holds the Apple push key and cannot read the alert.
4. A notification extension decrypts the alert on the phone.

A self-hosted server needs web push enabled (the default) and outbound HTTPS to solidping.io.
