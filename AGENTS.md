# AGENTS.md

Agent instructions for every coding agent. `CLAUDE.md` is a one-line `@AGENTS.md` stub: edit this file.

iPhone, iPad and Apple Watch app for SolidPing (`../solidping`). The dashboard runs in a web view; only what the web cannot do is native.

## Rules

- `Packages/SolidPingKit` is pure Swift (no UIKit, no WebKit) and builds for iOS, macOS and watchOS. Logic and its
  tests go there. `iOS/` holds the app, the widgets and the notification extension,
  `Watch/` the watch app. Its complications are the iPhone's widget, built from `iOS/Widgets`.
- The Xcode project, the `Info.plist` files and the entitlements are generated from `project.yml`: never commit them.
- No third-party dependency.
- Never rebuild a dashboard page natively.
- Secrets (session, push keys) live in the shared keychain (`SecureStore`), never in `UserDefaults` or the logs.
- The watch gets its session by asking the iPhone app (`WatchSync`). Never put it in an application context: the system
  writes those to disk.
- Only the server's own origin may load in the web view or send it messages (`Server.isSameOrigin`).
- Every text exists in Dutch: `Localization/nl.lproj`, and the `Resources` of the package for its own texts. The English text is
  the key. A text built as a `String` needs `String(localized:)` (`bundle: .module` in the package).
- Put an `accessibilityIdentifier` on every control.
- Never name a real company: use `acme`. PR titles are conventional commits.

## Contracts with the server

- Session: the dashboard's `localStorage` keys (`web/dash0/src/api/client.ts`), read in `Session.swift`.
- Alerts: `webpush.Message` (`server/internal/webpush/sender.go`), read as `PushMessage`.
- Relay: `POST /api/v1/push/apns/{environment}/{token}`. The APNs payload carries the body in `wp` (base64).
- Menu: `window.solidpingApp` (`wiki/features/native-app-bridge.md`). Without `menu-shown`, the app shows its own settings button.
- Provider sign-in: `/d/auth/app?client=ios`, back to `io.solidping.app://auth`.

## Apple

- Team `W6ZV98U42L`, app `io.solidping.app`, extensions `.widgets` and `.notifications`, watch app `.watchkitapp` with its
  `.watchkitapp.widgets`, group `group.io.solidping.app`.
- Critical alerts need Apple's approval. Until then `SPCriticalAlerts` is false and outages are time-sensitive.
- The watch app has no app group: it shares its keychain with its complications through `keychain-access-groups`.
- TestFlight: `gh workflow run testflight.yml` builds and uploads main. Its secrets are in the `app-store` environment,
  copied from gopass `apple/solidping/{asc,signing}`. The certificate and profiles expire on 2027-12-22.
