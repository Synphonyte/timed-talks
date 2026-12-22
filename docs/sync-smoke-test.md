# iCloud sync smoke test

Checks early that SwiftData, iCloud and `HistoryObserver` work together (milestone M1 in `plan.md`), and
whether the notifications for the planned sync status arrive.
It takes about ten minutes and uses its own data store, so your notes are not touched and the app
itself still does not sync.

You need two devices signed in to the same Apple Account with iCloud Drive turned on (iPhone, iPad or
Mac), and admin access to the Apple Developer team.

## Set up in Xcode

Do not commit these changes. They are added properly in M5.

1. Select the project, the target TimedTalks, then **Signing & Capabilities**.
2. **+ Capability > iCloud**. Tick **CloudKit**, press **+** under Containers and add
   `iCloud.com.synphonyte.TimedTalks`. The name must be exactly this one. If it stays red, press the
   refresh button below the list.
3. **+ Capability > Background Modes**. Tick **Remote notifications**.

A CloudKit container cannot be deleted later. This is the one M5 will use, and the test only touches
its development environment, which can be reset.

## Run

1. Run the app from Xcode on both devices. Builds from TestFlight would use the production
   environment, which has no schema yet.
2. On both, open the test tube menu above the note list, choose **iCloud Sync Test**, then **Start**.
   The log says "Opened with 0 notes" and, if the notifications work, "Setup finished".
3. On the first device press **Add Note**. "Export finished" should follow after a few
   seconds. Go on without it if it does not appear.
4. On the second device "Received from another device: Test at …" should appear, usually within a
   minute. If not, leave the app and open it again, which also starts an import.
5. Repeat it in the other direction.
6. On both devices note the number next to **Sync notifications received**, and whether the log has
   "Import finished" and "Export finished" lines.

**Passed** if the note is reported on both devices, once each, and a device never reports its own notes
as received. Every line with ❌ is worth reporting, with its text.

**The sync notifications are a separate result.** The sync status planned for M5 uses
`NSPersistentCloudKitContainer.eventChangedNotification`, and Apple does not document that SwiftData
posts it. If notes arrive but the number stays at 0, or no import is ever logged, sync itself works but
the status needs another source. Please report that too.

If the app stops when you press Start, the iCloud capability is missing from that build.

## Clean up

Discard the changes to the project and the new entitlements file:

```sh
git restore TimedTalks.xcodeproj TimedTalks-Info.plist
git clean -i -- '*.entitlements'
```

In the [CloudKit Console](https://icloud.developer.apple.com) choose the container and **Reset
Environment** for Development.
