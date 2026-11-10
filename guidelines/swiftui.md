# SwiftUI

## Project
- XcodeGen (`ios/project.yml`) generates the Xcode project; never hand-edit `.xcodeproj`. Run `xcodegen generate`
  after adding or removing files.
- iOS 26, Swift 6 with strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`).
- Folders: `App/` app-wide state and services, `Features/` one folder or file per screen, `API/` or `Data/` storage
  and transport, `Resources/`. Pure logic in the `<App>Logic` package.
- One `@Observable` app model for shared state; screen-local state stays in the view. Cross-screen requests go
  through properties on the app model that the screen consumes and clears.
- One `.sheet(item:)` per screen with an enum of sheets; several `.sheet` modifiers on one view are unreliable.

## Design
- The app's `DESIGN.md` is the authority for palette, type and layout. Use the app's `Theme` tokens, never raw colours.
- Concepts first for anything visually new: images into `assets/brand/<topic>/`, Ash picks, then build.

## Feel and accessibility
- Springs for interaction, `sensoryFeedback` for haptics; continuous motion only when it means something.
- Respect Reduce Motion, Reduce Transparency, Increase Contrast and Dynamic Type. VoiceOver labels on custom controls.
- Every tappable control gets an `accessibilityIdentifier`: UI tests and any voice or parity checks key on it.

## Platform behaviour
- Work that must survive Ash switching apps (a network reply, a save) asks for background time
  (`UIApplication.beginBackgroundTask`, ~30 s) and ends it when done; iOS suspends an app almost at once otherwise.
- Sign-in pages open in `ASWebAuthenticationSession` over the app, not Safari, so the app keeps running.
- Long-running audio or workouts need the matching background mode, declared in `project.yml`.
