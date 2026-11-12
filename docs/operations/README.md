# Operations

## Devices
| | |
|---|---|
| iPhone | `00008120-001851262232201E` (Ash's iPhone 14 Pro) |
| Watch | `00008310-00010789343A601E` (Apple Watch Series 10) |
| Bundle | `dev.ashrk.Touchpane` |

## Build and install
```sh
cd ios && xcodegen generate
xcodebuild -project Touchpane.xcodeproj -scheme Touchpane -configuration Debug -destination 'id=00008120-001851262232201E' \
  -derivedDataPath /tmp/Touchpane-dev -allowProvisioningUpdates build
xcrun devicectl device install app --device 00008120-001851262232201E /tmp/Touchpane-dev/Build/Products/Debug-iphoneos/Touchpane.app
```
Watch (when the iPhone install doesn't carry it over):
`xcrun devicectl device install app --device 00008310-00010789343A601E /tmp/Touchpane-dev/Build/Products/Debug-iphoneos/Touchpane.app/Watch/TouchpaneWatch.app`

Mac: build the `TouchpaneMac` scheme with `-destination 'platform=macOS'`, copy it to `/Applications/Touchpane.app`
(`ditto`) and run that one copy (`open`, never `open -n`). The Mac firewall is on in stealth mode: it silently drops the
Watch's connections to any Touchpane it hasn't allowed ("Can't reach the Mac" on the Watch, 12 Nov). Allow the
`/Applications` copy once in System Settings > Network > Firewall > Options, or with
`sudo /usr/libexec/ApplicationFirewall/socketfilterfw --add /Applications/Touchpane.app --unblockapp /Applications/Touchpane.app`.

## Pairing
On the Mac, Overview > Pair shows a QR code; scan it with Touchpane on the iPhone and the Watch pairs on its own (D11).
Pairing again replaces the old key. A typed code pairs for motion only.

Error 4016 or "Locked": the phone is locked or out of reach. Details: the harness's `ios-ship-to-device` skill.

## Tests
```sh
cd ios/TouchpaneLogic && swift test
```

## Why a calibration failed
Every attempt is saved at the fit check, failed ones too, in `~/Library/Application Support/Touchpane/Sessions/`.
`python3 scripts/analyze-calibration.py` (newest session, or pass a path) compares how far the wrist turned between
neighbouring targets with how much two touches of the same target differed, lists retries, and counts touch windows
with holes in the stream.
