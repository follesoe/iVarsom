# Widget layout checks

The widget content is shared with the app module so `WidgetLayoutTests` renders
the shipping views, without compiling production sources into the test target.
`WarningWidgetView` supplies WidgetKit's read-only family to `WarningWidgetContent`.

Run the render checks with Xcode 27.3:

```sh
xcodebuild test -project Skredvarsel.xcodeproj -scheme Skredvarsel \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=latest' \
  -only-testing:SkredvarselTests/WidgetLayoutTests \
  -resultBundlePath build/widget-layout.xcresult
xcrun xcresulttool export attachments --path build/widget-layout.xcresult \
  --output-path build/widget-layout-images
```

The matrix covers every iOS widget family, including extra-large portrait,
small and modern phone canvases, default text settings, and enlarged text in
all eight supported UI locales (594 renders). Each
canvas renders a long forecast, a long Swedish name with a saved forecast and
emergency message, an Icelandic name with a saved forecast, a split Swedish
region chosen by name and one for the current position, and an unavailable
forecast. Each image has a transparent gutter: the test fails if content draws
outside the widget bounds. PNG attachments are retained for visual review.
These are layout checks, not exact-pixel snapshots tied to an OS font version.

Widget text scales through XXX Large. Beyond that, the fixed canvas keeps that
size; VoiceOver still reads the full forecast, emergency message, and freshness
information. Forecast summaries and long region names may end in an ellipsis;
the download/saved status and danger level must remain visible.

Also inspect `iOSPreviews.swift` and `watchOSPreviews.swift` in Xcode's canvas.
Their timelines include the same stress fixtures, including the watch-only
corner complication. Native previews are needed to inspect the surrounding
watch face, curved labels, Lock Screen, tinted mode, and StandBy presentation;
the image renderer tests the content, not those system-owned surfaces.

The project shares only the `Skredvarsel` scheme. If a native preview needs a widget
extension scheme, create a local one in **Product → Scheme → Manage Schemes**.
If Live mode stalls while preparing a simulator, Selectable mode can still
render the native widget presentation and each timeline entry for inspection.
