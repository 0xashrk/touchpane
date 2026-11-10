# Operations

## Devices
| | |
|---|---|
| iPhone | `00008120-001851262232201E` (Ash's iPhone 14 Pro) |
| Bundle | `dev.ashrk.Touchpane` |

## Build and install
```sh
cd ios && xcodegen generate
xcodebuild -project Touchpane.xcodeproj -scheme Touchpane -configuration Debug -destination 'id=00008120-001851262232201E' \
  -derivedDataPath /tmp/Touchpane-dev -allowProvisioningUpdates build
xcrun devicectl device install app --device 00008120-001851262232201E /tmp/Touchpane-dev/Build/Products/Debug-iphoneos/Touchpane.app
```
Error 4016 or "Locked": the phone is locked or out of reach. Details: the harness's `ios-ship-to-device` skill.

## Tests
```sh
cd ios/TouchpaneLogic && swift test
```
