# Productivity

Phase 0 prototype for a notes and calendar app on iPhone and Mac. It exists to
answer three questions before anything bigger is built:

| Test | Target |
|---|---|
| Sync | 10 timed notes arrive, median under 30 s |
| Alarms | 20 alarms, none more than 10 s late or missed |
| Handwriting | 20 pages, at least 16 quicker to correct than to type |

The targets are starting points. Change them in `Productivity/Results/ResultsView.swift`.

## Run it

Needs Xcode 27, macOS 26 or later, and iOS 26.1 or later. Open
`Productivity.xcodeproj` and run on My Mac or a simulator. No account is needed,
and notes stay on that device.

### Run on an iPhone and turn on sync

iCloud sync needs a paid Apple Developer Program membership.

1. Add your account in Xcode > Settings > Accounts.
2. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill in
   your team ID and a bundle ID you own. Git ignores this file.
3. Open the target's Signing & Capabilities tab and let Xcode create the app ID.
   Under iCloud, check that the container in the list is ticked.
4. Run on both devices, signed in to the same iCloud account.

Turning sync on later uploads notes already on that device.

## Run the tests

**Sync.** Keep the app open on both devices. On one, tap "Add timed test note".
The other times its arrival. When both have settled, their match codes should be
identical. Then try editing the same note on both while offline: the last save
wins, and both versions should be under History.

**Alarms.** Try locked, Silent mode, a Focus, and overnight. If the app was open,
it records when the system started the alarm. That doesn't prove you could hear
it, so tap the result to correct it. Otherwise it asks you how it went. iPhone uses
AlarmKit. Mac uses notifications, which a Focus can silence.

**Handwriting.** Scan 20 of your own pages, including the messy ones. Correct the
text and dates, then save. The app compares your correcting time with typing at
40 words a minute. Text is recognized on the device.

The Results tab scores each device separately.

## Known limits

- Date headers are recognized in English only.
- A header is a date alone on a line, or followed by punctuation or a time.
- Sync timing compares two devices' clocks, so it can be off by a second or so.
- A scanned page with several dates stores its image once per note.

- The iOS 27 simulator refuses alarm permission without asking. Turn it on in the
  simulator under Settings > Apps > Productivity. It also plays no alarm sound.
- If a Mac alarm says it isn't allowed, turn on Productivity in System Settings >
  Notifications. In testing, macOS refused outright when the app ran from a
  temporary folder, so run it from Xcode.

## Unit tests

```bash
xcodebuild test -scheme Productivity -destination 'platform=macOS'
```
