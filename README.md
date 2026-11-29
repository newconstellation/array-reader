# Array Reader

iPhone app that shows, for each line array in a system design, the inter-box splay angles,
the rigging setting per box, the frame pick point and site angle. Tap boxes off as you pin them.

Independent tool, not affiliated with any loudspeaker manufacturer.

## Status
- Works now: app shell, array list, per-array side-view diagram, per-box angle/pin list with checkoff, JSON import.
- Provisional: reading the text of an exported installation/mechanical report PDF. The patterns are a guess until tested on a real report.
- Not possible: reading native project files directly. Project (.xmlp), .xmlc and Network Manager (.nwm) files are encrypted, so the app reads the exported report instead.

## Build
Requires Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

    xcodegen generate
    open ArrayReader.xcodeproj

Core parsing tests run without Xcode UI: `swift test`.
