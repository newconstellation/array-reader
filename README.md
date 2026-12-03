# Array Reader

iPhone app that shows, for each line array in a system design, the inter-box splay angles,
the rigging setting per box, the frame pick point and site angle. Tap boxes off as you pin them.

Independent tool, not affiliated with any loudspeaker manufacturer.

## Status
- **Soundvision report PDF**: supported. Reads groups (nested), each source's bumper and setting, pick-up hole, fixations, motors, site/azimuth, weights, motor loads, mechanical warnings, and the per-box table (angle, site, top/bottom Z, Panflex). Checked against a Soundvision 2026.4 report.
- Native Soundvision project (.xmlp), .xmlc and Network Manager (.nwm) files are encrypted, so the app asks for the exported report instead.
- **Clair Bros Canvas speaker report PDF**: supported. Reads every array on the page (they sit side by side), each box's model and splay, the rigging mode (compression / hard pin), slider, top angle and trim, bottom angle and trim, front/rear pick and loads, and the circuits: a CKT number drives the boxes it sits level with. NFC (near field compensation) isn't shown, since it doesn't affect flying. Canvas project files (.can) can't be read, so the app asks for the report.
- **Martin Audio DISPLAY rigging report PDF**: supported. Reads the box types and splays, design aim, bottom angle, mounting method, lift point and its height, total mass and front/rear loads. Checked against a WPL report.
- **MAPP 3D project (.mapp)**: supported. The project is a ZIP of XML, so the app reads it directly: layers, grid, tilt, pan, and each element's splay and tilt (line arrays, point-source arrays and single loudspeakers).
- **MAPP 3D Loudspeaker System Report PDF**: supported. Adds front/rear pick-up loads, total weight and distance to base, which the project file doesn't store.
- **d&b ArrayCalc project (.dbpr) and ArrayCalc Viewer file (.dbev)**: supported. Both are plain SQLite databases, read directly: line arrays with frame, frame angle, front/rear/single-point pick holes and loads, per-cabinet splay and aim; point sources and sub arrays with each cabinet's tilt/pan. Left/right pairs show as "Name" and "Name (mirror)".

## In the app
- **Projects**: every imported file is kept on the phone, newest first. Swipe to delete. Settings (gear) holds the units switch.
- **Units**: metric or imperial, for heights, coordinates and weights, whatever the design file used. Angles never change.
- **Amp channels and jumpers**: each box shows the amp channel (ArrayCalc: amp name, model, channel A–D) or processor output (MAPP 3D) feeding it. Neighbouring boxes on the same channel are jumpered: the box list says "Link 2: jumper to #4" and the drawing brackets them. Soundvision reports carry no amp data, so links and amp channels can be set by hand: tap the circles beside the boxes to pick them, then Link, Unlink or Amp…. Hand-set values are saved with the project and marked with a pencil.
- **Link mode**: tension or compression, for ArrayCalc SL-Series arrays.
- **Hang drawing**: subs are drawn as rectangles, line-array boxes as wedges. Grows with the number of boxes; shows the pickup bar (M-BAR, SL-Series frames, MAPP grids named …-Forward / …-Rearward) overhanging the rear in the forward position or the front in the rearward / maximum up-tilt position, and front and rear pick lines when the array hangs from two motors.

## Using it
Soundvision: export the report as a PDF. MAPP 3D: use the .mapp project file, or the Loudspeaker System Report PDF for loads. ArrayCalc: use the .dbpr project or the .dbev Viewer file. Clair Bros Canvas: print the speaker report to PDF. Martin Audio DISPLAY: print the rigging report to PDF. AirDrop it to the phone and pick Array Reader in the list of apps, open it from Files, or tap Import in the app.

## Build
Requires Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

    xcodegen generate

The app's Info.plist (App/Info.plist) is checked in: it declares the .dbpr, .dbev, .mapp and PDF document types that put Array Reader in AirDrop's and the share sheet's app list.
    open ArrayReader.xcodeproj

App icon: `App/Assets.xcassets/AppIcon.appiconset` (single 1024px image, iOS makes the other sizes). Its source drawing is `design/app-icon.svg`. In a hand-made Xcode project, add `App/Assets.xcassets` to the ArrayReader target and set App Icon to `AppIcon` under General > App Icons.

Core parsing tests run without Xcode UI: `swift test`.
