# Array Reader

iPhone app that shows, for each line array in a system design, the inter-box splay angles,
the rigging setting per box, the frame pick point and site angle. Tap boxes off as you pin them.

Independent tool, not affiliated with any loudspeaker manufacturer.

## Status
- **Soundvision report PDF**: supported. Reads groups (nested), each source's bumper and setting, pick-up hole, fixations, motors, site/azimuth, weights, motor loads, mechanical warnings, and the per-box table (angle, site, top/bottom Z, Panflex). Checked against a Soundvision 2026.4 report.
- Native Soundvision project (.xmlp), .xmlc and Network Manager (.nwm) files are encrypted, so the app asks for the exported report instead.
- **MAPP 3D project (.mapp)**: supported. The project is a ZIP of XML, so the app reads it directly: layers, grid, tilt, pan, and each element's splay and tilt (line arrays, point-source arrays and single loudspeakers).
- **MAPP 3D Loudspeaker System Report PDF**: supported. Adds front/rear pick-up loads, total weight and distance to base, which the project file doesn't store.
- **d&b ArrayCalc project (.dbpr) and ArrayCalc Viewer file (.dbev)**: supported. Both are plain SQLite databases, read directly: line arrays with frame, frame angle, front/rear/single-point pick holes and loads, per-cabinet splay and aim; point sources and sub arrays with each cabinet's tilt/pan. Left/right pairs show as "Name" and "Name (mirror)".

## Using it
Soundvision: export the report as a PDF. MAPP 3D: use the .mapp project file, or the Loudspeaker System Report PDF for loads. ArrayCalc: use the .dbpr project or the .dbev Viewer file. AirDrop or save it to Files, then tap Import in the app.

## Build
Requires Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

    xcodegen generate
    open ArrayReader.xcodeproj

Core parsing tests run without Xcode UI: `swift test`.
