# GymMane on Apple Watch

> Made in this fork, not part of the original GymMane. It's new and has only been tested in Apple's
> simulator, so expect bugs. Based on GymMane by InlitX.

An Apple Watch app that logs your workouts on its own. Your routines come from the iPhone, you train
with the watch, and the finished workout goes back into your GymMane history. The iPhone doesn't need
to be nearby while you train.

<img src="docs/apple-watch/home.png" width="170" alt="Today's routine on the watch"> <img src="docs/apple-watch/set.png" width="170" alt="Logging a set"> <img src="docs/apple-watch/rest.png" width="170" alt="Rest timer"> <img src="docs/apple-watch/list.png" width="170" alt="Exercises of the workout">

You need an Apple Watch with **watchOS 10** or later (Series 4 and newer) and an iPhone with GymMane.

## What it does

- **Today's routine** first, then the rest of your routines, with the weights and reps GymMane suggests.
- **Log a set** with one tap. Turn the Digital Crown to change reps, or tap the weight and turn to
  change that. On watches with the double tap gesture, double tap logs the set or skips the rest.
- **Rest timer** that taps your wrist when it's over, with +15 s and Skip.
- **Timed sets** with a countdown, cardio with time and distance, supersets, warm-ups, reps per side,
  kg and lb.
- **Quick workout** with any exercise, and extra exercises or sets in the middle of a workout.
- A workout in progress is saved all the time, so it's still there if the app closes.

Not there yet: heart rate, calories and rings (they need Apple's Health permission, which sideloading
tools often break), complications, and languages other than English. Exercise names do follow the
iPhone app's language.

## Install

The watch app is inside the iPhone app's IPA, so there is only one file:
**GymMane-unsigned.ipa**. Sign in to GitHub, open the newest green run of
[Build iOS](../../actions/workflows/build-ios.yml), download **gymmane-ios-unsigned** under Artifacts
and unzip it. GitHub removes artifacts after a while; if it's gone, run the workflow again in your own
fork.

**With a Mac:** the most reliable way. Open `ios/Runner.xcworkspace` in Xcode after
`flutter build ios --config-only`, choose your team for the `Runner`, `GymManeWidgets` and
`GymManeWatch` targets, change the bundle IDs to your own (also `WKCompanionAppBundleIdentifier` in
`ios/GymManeWatch/Info.plist`), and run it on your iPhone.

**Without a Mac:** the tool has to sign and install the watch app too, and not all of them do.
Sideloadly with a free Apple ID is reported to leave it out.
[WatchBridge](https://github.com/AdminZachary/WatchBridge) (Windows, macOS, Linux) is made for this.
It's a young, unofficial project that asks for your Apple ID, so read about it first and use a
secondary Apple ID.

Either way:

1. Turn on **Developer Mode** on the iPhone and on the watch: Settings › Privacy & Security › Developer
   Mode. The watch only shows it after a computer has tried to connect to it.
2. With a free Apple ID, both apps stop opening after 7 days until you install them again. Install over
   the old one, don't delete it, or you lose your data.

## First use

1. Open GymMane on the iPhone once, then on the watch. Your routines show up by themselves.
2. Allow notifications on the watch. That's how it taps your wrist when the rest is over.
3. On the watch, go to Settings › General › Return to Clock › GymMane and choose **After 1 hour**, so
   it stays open between sets.

On the iPhone, **Settings › Data & backup › Apple Watch** shows when it last synced and has a
**Sync now** button. Workouts done on the watch wait there until the iPhone has them, also if it's
off or far away.

Suggested weights are worked out by the iPhone. If you do the same routine twice on the watch without
opening GymMane on the iPhone in between, the second time starts from the older numbers.

## For developers

- `ios/GymManeWatch` is the watch app (SwiftUI). `WatchModels.swift` has the workout logic and no
  dependencies, with tests in `ios/GymManeWatchTests`.
- `lib/services/apple_watch_plan.dart` builds what the watch receives and `apple_watch.dart` files what
  it sends back, through `ios/Runner/Bridges/AppleWatchBridge.swift` and WatchConnectivity.
- No network, no account, no entitlements.
- The **Apple Watch** workflow runs both sets of tests and takes simulator screenshots.
