# Array Reader

iPhone app that shows, for each line array in a system design, the inter-box splay angles,
the rigging setting per box, the frame pick point and site angle. Tap boxes off as you pin them.

Independent tool, not affiliated with any loudspeaker manufacturer.

## Status
- **Soundvision report PDF**: supported. Reads groups (nested), each source's bumper and setting, pick-up hole, fixations, motors, site/azimuth, weights, motor loads, mechanical warnings, and the per-box table (angle, site, top/bottom Z, Panflex). Checked against a Soundvision 2026.4 report.
- Native Soundvision project (.xmlp), .xmlc and Network Manager (.nwm) files are encrypted, so the app asks for the exported report instead.
- Planned: d&b ArrayCalc (MVR export) and Meyer MAPP 3D (system report / CSV) readers.

## Using it
In Soundvision, export the report as a PDF, AirDrop or save it to Files, then tap Import in the app.

## Build
Requires Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

    xcodegen generate
    open ArrayReader.xcodeproj

Core parsing tests run without Xcode UI: `swift test`.
