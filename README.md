# ProductPageKit

ProductPageKit keeps an app's App Store product page and its Google Play,
Amazon Appstore and Microsoft Store listings in its repository and pushes them
to the stores from one command-line tool:

- the copy, in an Xcode String Catalog with translation states, and a local
  page for reviewing and editing it
- screenshots captured from the running app on iPhone, iPad, iPhone Duo, Apple Watch, Mac and Apple TV
  simulators and on Android emulators and devices, then framed in the app's
  own look by Swift code you write
- the product page header and search result videos, rendered from the same
  captures
- subscriptions and one-time purchases from a product catalogue, and the
  local StoreKit configuration file
- custom product pages
- product page optimization experiments, with up to three screenshot
  treatments
- App Review screenshots of the in-app purchases
- TestFlight builds, archived for every platform and uploaded with the same
  API key
- the Google Play listing's text, screenshots, feature graphic and TV banner
- the Amazon Appstore listing's text, screenshots, icons and Fire TV
  graphics, pushed to the app's next version or exported for a first one
- the Microsoft Store listing's text, Windows screenshots and icon, pushed to
  the app's next submission or exported for a first one
- a Linux app's text and screenshots, for the project to write the AppStream
  metadata from that GNOME Software, KDE Discover and Flathub list it by

The app decides when a screen is ready, so a capture never waits a fixed
time. Generated files live in `~/Library/Caches`, and archives in Xcode's
Archives folder, never in the repository.
Every command that writes to a store reads first, prints a plan of the
changes, asks once, then applies exactly that plan.

## Requirements

- macOS 26 and Xcode 26 (Swift 6.2)
- Apps on iOS 26, iPadOS 26, tvOS 26 or macOS 26, built with SwiftUI
- An App Store Connect API key with App Manager access
- For Google Play: a Google Cloud service account's JSON key, invited in the
  Play Console under Users and permissions with permission to manage the
  store presence
- For Amazon pushes: a security profile with the App Submission API, and an
  app with a live version in the Amazon Appstore
- For Microsoft Store pushes: an app registration in the Microsoft Entra
  tenant Partner Center is linked to, and an app with a submission there
- For Android captures: the Android SDK's platform-tools and emulator, from
  Android Studio or `$ANDROID_HOME`

## How it fits together

ProductPageKit ships two libraries:

| Library | Linked by | Does |
| --- | --- | --- |
| `ProductPageKitCapture` | your app, in Debug only | Names the app's screens as scenes, moves between them on request, and says when each is ready. |
| `ProductPageKit` | a small tools package in your repository | Builds the app, drives simulators, the Mac app and Android emulators, frames and renders, and talks to the stores. |

`ProductPageKitCapture` compiles to nothing outside `DEBUG`, so a Release
build carries none of it. The tools package holds your configuration and your
themes as Swift code.

## Setting it up

### 1. The tools package

Add `Tools/ProductPage` to the app's repository:

```swift
// Tools/ProductPage/Package.swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ProductPage",
    platforms: [.macOS(.v26)],
    dependencies: [.package(url: "https://github.com/jsondergaard/ProductPageKit", from: "1.0.0")],
    targets: [
        .executableTarget(name: "productpage", dependencies: [.product(name: "ProductPageKit", package: "ProductPageKit")]),
    ]
)
```

```swift
// Tools/ProductPage/Sources/productpage/main.swift
import ProductPageKit

await ProductPageKit.main(example)
```

```swift
// Tools/ProductPage/Sources/productpage/Example.swift
import Foundation
import ProductPageKit

let example = Project(
    name: "Example",
    bundleID: "com.example.app",
    xcode: .project("App/Example.xcodeproj", scheme: "Example"),
    locales: [StoreLocale("en", store: "en-US"), StoreLocale("da", store: "da")],
    appearance: .dark,
    platforms: [
        .iPhone(shots: ["inbox", "detail", "settings"]),
        .mac(window: CGSize(width: 1280, height: 800), shots: ["inbox", "detail"]),
    ],
    reviewScreenshots: [.inAppPurchases(test: "ExampleTests/ReviewScreenshot/capture()")],
    frames: ExampleFrames(),
    videos: ExampleMotion(),
    icon: "Assets/icon-1024.png",
    metadata: Metadata(
        urls: URLs(marketing: "https://example.com", support: "https://example.com/support",
                   privacy: "https://example.com/privacy"),
        copyright: "2026 Example",
        requiredLinks: [.description: [Metadata.appleEULA]],
        fallbackKeywords: "notes,tasks",
        reviewAccount: .environment(name: "DEMO_ACCOUNT_EMAIL", password: "DEMO_ACCOUNT_CODE"),
        reviewContact: .environment(prefix: "ASC_CONTACT_")
    ),
    products: Products(
        source: .command("swift run --quiet --package-path Server AppStoreProducts"),
        serverNotifications: URL(string: "https://example.com/v1/app-store/notifications"),
        storeKit: StoreKitFile(path: "App/Example.storekit", teamID: "ABCDE12345")
    ),
    builds: Builds()
)
```

Run it from anywhere in the repository:

```bash
swift run --package-path Tools/ProductPage productpage
```

Paths in the configuration are relative to the repository root. The tools
build in the debug configuration, which `swift run` uses.

### 2. Credentials

Put the API key's details in the repository's `.env`, which belongs in
`.gitignore`. Exported variables take priority over the file.

```bash
ASC_ISSUER_ID=…
ASC_KEY_ID=…
ASC_KEY_PATH=…/AuthKey_XXXXXXXXXX.p8
```

For Google Play, `PLAY_KEY_PATH` names the service account's JSON key file,
or `PLAY_KEY_JSON` holds the key itself, as a CI secret would:

```bash
PLAY_KEY_PATH=…/play-publisher.json
```

For Amazon, create a security profile on the Developer Console's API Access
page, attach it to the App Submission API there, and use its client ID and
secret. `amazon export` needs neither.

```bash
AMAZON_CLIENT_ID=amzn1.application-oa2-client.…
AMAZON_CLIENT_SECRET=…
```

For the Microsoft Store, register an application in the Entra tenant linked to
Partner Center, give it the Manager role there under Users, and create a client
secret. `microsoft export` needs none of them.

```bash
MICROSOFT_TENANT_ID=…
MICROSOFT_CLIENT_ID=…
MICROSOFT_CLIENT_SECRET=…
```

The App Review account and contact details are read from variables the
configuration names, and plans never print the password.

### 3. The app

Add the package to the app's Xcode project and link `ProductPageKitCapture`
to the app target. Then describe the app's screens as scenes, each backed by
fixture data, so a capture needs no server and no account:

```swift
#if DEBUG
import ProductPageKitCapture

enum Scene: String, CaptureScene {
    case inbox, detail, settings

    // Drawn from a launch of its own, because the app decides it at launch.
    var launchPolicy: CaptureLaunchPolicy { self == .settings ? .relaunch : .inProcess }

    @MainActor static let director = CaptureDirector<Scene>()
}
#endif
```

The root view hands the director a closure that puts the app in a scene:

```swift
WindowGroup {
    RootView(model: model)
        #if DEBUG
        .captureDirector(Scene.director) { scene, variant in
            model = .fixture(scene, variant: variant)
        }
        .captureReady(model.hasLoaded)
        #endif
}
```

`productpage doctor` then checks Xcode, the simulators, the Android SDK and
devices, Screen Recording and the credentials.

## Commands

Run with no arguments in a terminal, `productpage` opens a menu of the
commands the project can run. Arrow keys move, return chooses, left arrow or
Escape goes back, and q quits. A command then asks for its options:
platforms, locales and shots are ticked with space, all of them to start, and
a push asks whether to show the plan and ask, show it only, or apply it
straight away. The menu prints the command line before running it, then
comes back to where it was.
Outside a terminal, no arguments prints the help.

| Command | Does |
| --- | --- |
| `screenshots capture` | Builds the apps and captures every platform's shots in every locale, Android's included, and the App Review screenshots, into the cache. |
| `screenshots frame` | Frames the captures with the project's theme, into the cache. |
| `screenshots edit` | Serves the theme's layout editor on 127.0.0.1 and opens it in the browser. |
| `screenshots push` | Frames, then makes each App Store screenshot set hold exactly the framed screenshots, uploading only files App Store Connect does not have. |
| `videos render` | Renders the header and search result videos from the captures, into the cache. |
| `videos push` | Renders, then uploads changed videos, waits for processing and places them on the editable iOS version. |
| `pages push` | Frames, then makes each custom product page match: promotional text, keywords and screenshots. Never submits. |
| `experiments push` | Frames, then makes each experiment hold its treatments' screenshots in every locale on iPhone and iPad. Never starts or submits. |
| `metadata check` | Checks the copy against the stores' limits and the configuration. No network. |
| `metadata push` | Makes the editable versions' text match the catalog. A platform's first version gets no What's New, which App Store Connect takes only once a version has been released there. |
| `metadata pull` | Writes App Store Connect's text into the catalog, What's New for every version included. |
| `release new <version>` | Adds What's New for a version, empty in every locale. |
| `review` | Opens the copy, screenshots and videos in the browser for reviewing and editing. |
| `products check` | Checks the product catalogue. |
| `products push` | Makes the in-app products match the catalogue: groups, subscriptions, one-time purchases, names, availability, prices, free trials, App Review screenshots and server notification URLs. Once App Review has approved a product, new text is a revision App Review approves with its next submission, and a subscription price is a change from two days on that leaves existing subscribers on what they pay. |
| `products storekit` | Writes the StoreKit configuration file from the catalogue. |
| `builds list` | Lists the builds App Store Connect has, newest first: version, platform, processing state and who can test them. |
| `builds upload` | Archives every platform as the next build, then uploads each to TestFlight. Never submits for review. |
| `play metadata push` | Makes each language's Google Play listing text match the catalog's `play.` copy, in one edit. |
| `play screenshots push` | Frames, then makes each Google Play image slot hold exactly the framed images, in one edit. |
| `play status` | Shows the tracks' releases, which listings differ from the catalog, and how many images each slot holds. Writes nothing. |
| `amazon metadata push` | Makes each language's text in the app's upcoming Amazon version match the catalog's `amazon.` copy. Never submits. |
| `amazon screenshots push` | Frames, then replaces each image slot of the upcoming Amazon version with the framed images. Never submits. |
| `amazon status` | Shows which listings of the upcoming Amazon version differ from the catalog, and how many images each slot holds. Writes nothing. |
| `amazon submit` | Has Amazon check the upcoming version, then submits it for review. |
| `amazon export <dir>` | Frames, then writes each language's text and images to folders laid out as the Developer Console asks for them. No network. |
| `microsoft metadata push` | Makes each language's text in the app's pending Microsoft Store submission match the catalog's `microsoft.` copy. Never submits. |
| `microsoft screenshots push` | Frames, then makes each image slot of the pending submission hold exactly the framed images. Never submits. |
| `microsoft status` | Shows where the app's latest submission is, which of its listings differ from the catalog, and how many images each slot holds. Writes nothing. |
| `microsoft submit` | Hands the pending submission in for certification. |
| `microsoft export <csv> <dir>` | Frames, then writes a folder for Partner Center's Import listings, from the file its Export listing saved. No network. |
| `export <dir>` | Copies the framed screenshots, the videos and the renders out of the cache. A custom page's or treatment's screenshots go in a folder of their own. `--platforms` and `--locales` narrow it; videos come only with an iOS platform. |
| `cache size`, `cache prune` | Shows what the cache holds; deletes the build, its logs, and files nothing points to. |
| `doctor` | Checks Xcode, the simulators, the Android SDK and devices, Screen Recording and the stores' credentials. |

Pushes take `--dry-run` to print the plan and stop, and `--yes` to apply
without asking; without a terminal, `--yes` is required. Commands that work
per locale take `--locales`, and those that work on screenshots take
`--platforms`, except `experiments push`, which always writes iPhone and iPad.

A push uploads screenshot sets six at a time; creating a localization or a
page runs alone, before what goes into it. A request App Store Connect or its
storage answers with 429 is sent again after the wait it asks for, and a read,
update, delete or upload part answered with a 5xx, or not answered in time,
after 2, 4, 8, 16 and 32 seconds; a create is not, since it may have gone
through, and the next push clears what it left. Framed
PNGs with grain run to several megabytes each; `output: .jpeg(quality: 0.95)`
makes them about a fifth of that.

A locale pairs the catalog's code with App Store Connect's:
`StoreLocale("nb", store: "no")`. A storefront the app has no localization
for names the language its screenshots are captured in:
`StoreLocale("es-MX", store: "es-MX", app: "es-419")`. Google Play's
language for each App Store Connect locale comes from one table:
`no` is `no-NO`, `es-MX` is `es-419`, `zh-Hans` is `zh-CN`, `he` is `iw-IL`,
`da` is `da-DK`. A project on Google Play with a locale the table lacks, or
two locales that are one Google Play language, stops with a problem.

Amazon lists in ten of App Store Connect's locales: `en-US`, `en-GB`,
`en-AU`, `de-DE`, `es-ES`, `fr-FR`, `it`, `ja`, `pt-BR` and `zh-Hans`. Its
commands leave the others out. The first locale is the listing's default
language, so it has to be one of the ten.

The Microsoft Store's languages come from a table too, in lower case as its API
writes them: `en-US` is `en-us`, `da` is `da-dk`, `no` is `nb-no`, `es-MX` is
`es-mx`. A project on the Microsoft Store with a locale the table lacks stops
with a problem.

## Capturing screenshots

`screenshots capture` builds each platform once, then launches the app once
per locale and moves it between scenes in process. After each move the app
reports ready: every `.captureReady` is true, the scene is active, and on a
Mac the window is key. Until then it says which of these it waits for: the
runner brings an app that is not in front forward, and names what a scene
still waited for when it gives up on it. Once the scene is ready, the runner
takes frames until two in a row match, so animations and late images settle
without a fixed wait. An app that left the front while it was photographed
is brought forward and photographed again. A view that loops on purpose
holds still when `\.isCapturingScreenshots` is true; one that cannot, such
as playing video, is marked `.captureMoving()` and left out of the
comparison.

- iPhone, iPad, iPhone Duo, Apple Watch and Apple TV run on cloned simulators, one for
  every four cores and every 4 GB of memory past 8, at most one per locale
  and one for the screens tests put up, with 9:41 in the status bar. Each
  boots without the background services no app's own screens draw on
  (widgets, Siri, Spotlight, Health, News and the like, after
  [SimSlim](https://github.com/MobAI-App/simslim)): about 100 processes and
  3 to 4 GB with the app running, rather than 300 and 14 GB. Each takes the
  next locale left, so none waits on the others. Screens a test puts up
  take one of them first, which a fresh clone then replaces for the
  locales, or a clone of their own after the locales when a platform has
  one worker.
  Each runs on the newest runtime that has its device, and iPhone 6.9"
  never on a foldable. iPhone Duo's simulators boot folded, so each is
  opened flat after it boots, by the hinge event Device Hub's slider sends,
  and captured on its inner display, which is landscape.
- Apple Watch is the watch app, built by its own scheme and found by its
  own bundle id, on the largest watch: Ultra's 422 × 514, the
  `APP_WATCH_ULTRA` set on the iOS page. The watch app links
  `ProductPageKitCapture` and directs its scenes as a phone app does. Its
  simulator takes no status bar override, appearance or text size, so the
  clock shows the time of the capture and the app draws dark at the
  system's text size. A component on a watch is drawn by `ImageRenderer`,
  at a fitting or fixed height.

  ```swift
  .appleWatch(XcodeApp(scheme: "ExampleWatch", bundleID: "com.example.app.watchkitapp"), shots: ["today"])
  ```
- The app runs in each locale it captures. The simulator itself, which
  draws the status bar and the system's own screens, stays in the primary
  locale unless `simulatorLocale: .captured` moves it to each in turn. That
  shows 09.41 in a Danish clock, but costs a reboot per locale on an iPad.
- One `xcodebuild` build or archive runs at a time on the Mac, for every
  app: a capture's build waits for another run's archive, and says so,
  since two compiles at once run a Mac out of memory.
- `build: .deleteAfterRun` deletes the build when a run ends, so the cache
  keeps only captures and what is drawn from them. The next run builds from
  scratch.
- The Mac needs Screen Recording permission for the terminal, and the screen
  unlocked.
- Shots are named from their place in the platform's list: `01_inbox.png`. A
  scene the app does not have stops the run before the first capture.
- A shot can carry a variant: `Shot("library", variant: "pro")`.
- `--shots` captures any scene, store list or not, and `--dry-run` prints the
  launches.
- A capture is kept when its app, device and settings are the ones it was
  taken from. The app is every byte of the `.app` bundles the build wrote,
  UI test runners included; the device is the simulator and its runtime, or
  the Mac's system and window; the settings are the project's appearance,
  text size, status bar and locale policy, and the size of each served
  capture file. A platform with nothing left to take neither boots a
  simulator nor launches the app. A status bar that shows the time of the
  run keeps the time of the run that took each capture. `--force` takes
  everything again.
- A capture of one flat colour, or one that shows the same screen as
  another scene's capture in its locale, stops the run and is not kept, so
  the next run takes it again. The second is an app that never reached the
  scene, still showing the one before. Variants of one scene may match.
- `-ProductPageScene <name>` opens the app on a scene without a runner, which
  is how UI tests reach a fixture.

### Files the app reads

A project's `files` are what the app reads while it is captured, such as a
film its player plays, prepared once into the cache and served at
`http://127.0.0.1:<port>/<name>`, so a capture never waits on the network.
A path names a file, and its query is ignored.

An app that reads a server's API, whose answers one path and a query tell
apart, gets them from `answer(_:)`, which is asked first for every request,
with its method and, for a `POST`, its body. It answers with bytes, or with
one of the files under another path, served whole or in the range asked for;
nil falls through to the file the path names, for a `GET` or `HEAD` alone.

```swift
struct DemoMedia: CaptureFiles {
    var port: UInt16 { 8721 }
    var names: [String] { ["film.mp4", "poster.jpg"] }

    func prepare(in directory: URL, log: @escaping @Sendable (String) -> Void) async throws {
        // Downloads or makes each named file unless it is there.
    }

    func answer(_ request: CaptureFileRequest) -> CaptureFileAnswer? {
        switch request.path {
        case "/api.php" where request["action"] == "films":
            .data(Data(#"[{"id":1,"poster":"http://127.0.0.1:8721/poster.jpg"}]"#.utf8), contentType: "application/json")
        case let path where path.hasPrefix("/movie/"):
            .file("film.mp4")
        default:
            nil
        }
    }
}
```

The ledger stamps the files' sizes, not the answers: captures taken before
an answer changed are kept until `--force` takes them again.

### On Android

Android platforms are captured over adb, on an emulator booted without a
window for the run, or one already running, or a device by its serial:

```swift
platforms: [
    .androidPhone(.emulator("Pixel_9"), shots: ["inbox", "detail"]),
    .androidTablet10(.emulator("Pixel_Tablet"), shots: ["inbox"]),
    .androidTV(.device("192.168.0.20:5555"), shots: ["home"],
               app: AndroidApp(build: ["./gradlew :tv:assembleDebug"], apk: "tv/build/outputs/apk/debug/tv-debug.apk",
                               applicationID: "com.example.app.dev", activity: "com.example.tv.TvActivity")),
    .featureGraphic(),
    .tvBanner(),
],
android: AndroidApp(build: ["./gradlew :app:assembleDebug"], apk: "app/build/outputs/apk/debug/app-debug.apk",
                    applicationID: "com.example.app.dev", activity: ".MainActivity"),
play: GooglePlay(packageName: "com.example.app"),
```

A platform with no shots is captured for renders alone and needs no Google
Play listing. A platform runs `Project.android`, or an app of its own, such
as a TV build in an APK of its own. `screenshots capture` runs each app's
`build` commands at the repository root, once however many platforms run it
and one build on the Mac at a time, installs the APK, and starts `activity`
afresh for each scene with its name in the `productPageScene` extra and its
variant, if any, in `productPageVariant`. Once the scene is on screen and
holds still, the debug build logs `ready <scene>` under the tag
`ProductPage`, followed by the rect of each view a theme may draw attention
to, such as a card lifted off the screen, as `left,top,right,bottom` in the
screen's pixels. Those travel with the capture as its highlights.

```kotlin
val scene = intent.getStringExtra("productPageScene")
val variant = intent.getStringExtra("productPageVariant")
// once the scene has drawn
Log.i("ProductPage", "ready $scene")
```

A component is cut out of the screen it is shown on. The runner starts
`activity` with the component's name in `productPageComponent`, its state,
if any, in `productPageComponentState` and its variant in
`productPageVariant`; the app shows it in place and logs `ready <name>`, or
`ready <name>@<state>`, followed by the component's rect. The cut-out is
opaque, the screen behind it included, where an Apple platform's component
is drawn on its own over a clear background.

```kotlin
// once the card has drawn and holds still
val bounds = card.boundsInWindow()  // the activity fills the screen
Log.i("ProductPage", "ready plans@yearly ${bounds.left.toInt()},${bounds.top.toInt()},${bounds.right.toInt()},${bounds.bottom.toInt()}")
```

The runner then takes frames with `screencap` until two in a row match, as
on a simulator. The app runs in each locale's `app` language, set for the
app alone with `cmd locale set-app-locales` (Android 13 or later), in the
project's appearance and the font scale nearest its text size. Demo mode
shows 9:41, or the run's start, with full Wi-Fi and battery, no mobile
signal and no notifications. The device's night mode, font scale and demo
mode are put back when the run ends. An Android platform runs no tests. The
ledger keeps a capture while the APK's bytes, the device's build, screen
size and density, and the project's settings are the ones it was taken from.
The project's capture files reach the app at `127.0.0.1:<port>` through
`adb reverse`.

### Windows, Linux and anything else a command captures

ProductPageKit drives neither Windows nor Linux. A platform there names a
command that takes its captures, wherever the app runs:

```swift
.windows(CaptureCommand(run: "Tools/capture-windows", version: "git rev-parse HEAD:App"), shots: ["inbox", "detail"]),
.linux(CaptureCommand(run: "Tools/capture-linux", version: "git rev-parse HEAD:App"), shots: ["inbox", "detail"]),
```

Each command runs once for everything a run takes, at the repository root, with
two variables. `PRODUCTPAGE_REQUEST` names a JSON file:

```json
{"platform": "windows", "width": 1920, "height": 1080, "appearance": "dark", "filesPort": 8721,
 "locales": [{"code": "nb", "app": "nb", "scenes": [{"scene": "inbox", "file": "01_inbox.png"}]}]}
```

`PRODUCTPAGE_CAPTURES` names the folder it leaves each PNG in, as
`<code>/<file>`. The project's capture files are served on this Mac at
`filesPort` meanwhile. A PNG has the size asked for, the store's own unless the
command names another; one that is missing, of one colour, or the same as
another scene's stops the run. `version` prints what changes when the app does,
and the captures are kept while it prints the same; without it every run takes
them again. The command's output is in the cache's logs.

Code that runs at launch reads `Scene.director.launchScene`; anything else
reads `Scene.director.current`. A view marked `.captureHighlight()` is one a
theme may draw attention to, such as a card lifted off the screen; its rect
travels with the capture.

### Screens a test puts up

Some screens the app cannot show by itself. A test puts them up and reports
through a `CaptureDirector(host: .test)`. An App Review screenshot of the
in-app purchases is one, because StoreKit's sheet needs `SKTestSession`:

```swift
@Test(.enabled(if: CaptureHost.test.isControlled))
func capture() async throws {
    let director = CaptureDirector<ReviewScene>(host: .test)
    // put the screen up with .captureDirector(director) { _, _ in }
    await director.untilQuit()
}
```

A UI test that drives the system, such as the Home Screen or Safari, has no
view to report through. It hands the director what to do for each scene, and
the scene is ready when that returns:

```swift
func testRenders() async throws {
    try XCTSkipUnless(CaptureHost.test.isControlled)
    let director = CaptureDirector<Render>(host: .test)
    await director.direct { render, variant in
        // launch apps, press buttons, then say what moves on purpose
        return CaptureShown(moving: [])
    }
}
```

## Framing screenshots

A theme draws each screenshot on a canvas the size App Store Connect takes
for the platform. `ProductPageKitFrames` has the parts: `DeviceBezel` with a
`Style` for your own build of device, `TextColumn` and `TextStyle` with
balanced lines and `*accent*` spans, `Grain`, gradients and glows.

```swift
struct ExampleFrames: FrameTheme {
    func render(_ shot: FramedShot, on canvas: Canvas) throws {
        let size = canvas.size
        drawGradient(in: canvas.context, rect: canvas.bounds, top: .hex(0x1F2A44), bottom: .hex(0x0B0F1A))
        TextColumn(x: size.width * 0.08, top: size.height * 0.93, width: size.width * 0.84)
            .draw(shot.caption.headline, style: TextStyle(size: size.width * 0.09, weight: .bold, color: .hex(0xFFFFFF),
                                                          accent: .color(.hex(0x4F8AE8)), maxLines: 3), in: canvas.context)
        let capture = try shot.capture
        let width = size.width * 0.8
        let height = width * CGFloat(capture.height) / CGFloat(capture.width)
        let screen = CGRect(x: size.width * 0.1, y: size.height * 0.62 - height, width: width, height: height)
        DeviceBezel(shot.platform.bezel, screen: screen).draw(capture, in: canvas.context)
    }
}
```

`FramedShot` has the capture, the shot's place in its set, the platform, the
locale, the caption from the catalog and the highlights. A frame can also
read other captures, files, or components: views drawn on their own on a
transparent background.

```swift
.captureComponents(Scene.director) { request in
    CaptureComponent(width: 390) { PlanCard(plan: .fixture) }
}
```

A theme's `sources(for:)` lists what each frame reads, and a capture run
takes exactly what the frames and videos list. A `FrameSubject` and a
`FramedShot` say which list a frame belongs to in `list`: `.store`,
`.customPage(key)` or `.treatment(key)`, so a theme can lay out a treatment's
shots differently from the store's.

Google Play platforms frame the same way, at its sizes: phone and tablet
screenshots 1080 × 1920, 1920 × 1080 and 2560 × 1440 unless a theme says
otherwise, any 16:9 or 9:16 size with each side 320 to 3840 pixels
accepted; TV screenshots 1920 × 1080 or 3840 × 2160; Wear OS's square, 384
to 3840; the feature graphic 1024 × 500; and the TV banner 1280 × 720. The
feature graphic and TV banner are captured on nothing: a theme lists in
`sources(for:)` what each draws from, such as a phone's captures, and each
has a caption like a screenshot's, under `screenshot.featureGraphic.` and
`screenshot.tvBanner.` unless named otherwise. Google Play takes a PNG
without alpha, so its images are written opaque. A
platform's `bezel` is nil for a graphic.

Amazon's platforms frame at its sizes:

| Platform | Size | Images |
| --- | --- | --- |
| `.fireTV` | 1920 × 1080 | 3 to 10 |
| `.fireTVIcon` | 1280 × 720, opaque PNG | 1 |
| `.fireTVBackground` | 1920 × 1080 | 1 |
| `.fireTablet` | 2560 × 1600, or 1920 × 1200, 1920 × 1080, 1280 × 800, 1280 × 720, 1024 × 600 or 800 × 480, either way up | 3 to 10 |
| `.amazonLargeIcon` | 512 × 512, transparent PNG | 1 |
| `.amazonSmallIcon` | 114 × 114, transparent PNG | 1 |
| `.amazonPromo` | 1024 × 500 | 1, optional |

A Fire TV or Fire tablet platform is captured on a device of its own, as
Android's are, or framed `like:` another platform:

```swift
platforms: [
    .androidTV(.emulator("tv"), shots: ["home", "guide", "player"]),
    .fireTV(like: .androidTV, shots: ["home", "guide", "player"]),
    .fireTablet(like: .androidTablet10, shots: ["inbox", "detail", "settings"]),
    .fireTVIcon(like: .tvBanner, "tvBanner"),
    .fireTVBackground(),
    .amazonLargeIcon(),
    .amazonSmallIcon(),
],
amazon: AmazonAppstore(appID: "com.example.app"),
```

The theme is then asked for the frame as the other platform's: the same
sources, layout and caption, on a canvas of Amazon's size. The theme draws
`.fireTVIcon()`, `.fireTVBackground()` and both icons as it draws the feature
graphic, but without a caption, so they have no keys in the catalog. The two
icons share the shot `amazonIcon`, and what the theme leaves transparent in
them stays transparent. Fire TV crops and covers the edges of two of the
images: the icon's art belongs in the 882 × 448 at its centre, and the
background's subject in the 1214 × 830 at its centre, to the right. A slot
that takes PNG alone is written as PNG whatever `output` says.

`.windows` frames at 1920 × 1080, takes any size from 1366 × 768 to 3840 × 2160
either way up, and holds up to ten. Microsoft asks for screenshots without
added logos or messages, so they have no caption. `.microsoftIcon()` is drawn
at 300 × 300, without a caption, and may be transparent.

`.linux` frames at 1920 × 1080, in the 16:9 AppStream suggests, takes any size
and holds up to ten, without captions, since Flathub asks for the app's window
alone. AppStream metadata names its screenshots by address, so there is nothing
to push: `export` copies them out for the project to publish beside it.

Frames are cached under a hash of everything drawn into them: the capture,
its highlights, the caption, the tools executable and the theme's
`layoutKey(for:)`. Editing a caption redraws that frame only, editing a theme
redraws them all, and framing an unchanged set takes no time. A theme that
reads its layouts from files returns each frame's layout as its key, so
editing one file redraws the frames it lays out.

A theme can give `editor` a `FrameEditor`: a page in the browser that
`productpage screenshots edit` serves, with each request it makes answered
by the editor. Its `FrameStudio` reads any frame's sources and caption as the
framer does, from sources the editor names, so the page can show a layout
drawn by the theme before it is saved. Without a theme, the captures are uploaded as
they are and must be a size App Store Connect takes.

## Videos

A motion theme declares the header and search result videos and draws their
stage. The package floats the devices and dissolves between their captures.

```swift
struct ExampleMotion: MotionTheme {
    let motion = Motion(seconds: 12, fps: 30, dissolve: 0.8)
    let assets = [
        CreativeAsset(.header, poster: 0, devices: [
            DeviceLayer(.iPhone, screens: ["inbox", "detail"], x: 0.75, top: 0.2, width: 0.08, firstChange: 2,
                        drift: CGVector(dx: 0.001, dy: 0.002)),
        ]),
    ]

    func stage(for asset: CreativeAsset) -> any MotionStage { ExampleStage(asset) }
}
```

The `MotionStage` supplies each device's look and glow, the caption, the
ground at a given time, and everything drawn over the devices. A device's
screen can also play a movie. Before anything is encoded, the run stops on a
missing or enlarged capture, a caption outside Apple's safe area, or a device
floating into the caption. The configuration is checked too: the frame rate,
and a poster frame inside the loop and clear of any dissolve.

## The copy

`AppStore.xcstrings` at the repository root is an Xcode String Catalog. Open
it in Xcode to edit every locale side by side, or run `productpage review`.

| Key | Field | Cap |
| --- | --- | --- |
| `name`, `subtitle` | App name and subtitle | 30 |
| `keywords` | Keywords | 100 |
| `promotionalText` | Promotional text | 170 |
| `description` | Description | 4000 |
| `whatsNew.<version>` | What's New for that version | 4000 |
| `play.title` | Google Play title | 30 |
| `play.shortDescription` | Google Play short description | 80 |
| `play.fullDescription` | Google Play full description | 4000 |
| `amazon.title` | Amazon display title, or `play.title`, or `name` | 200 |
| `amazon.shortDescription` | Amazon short description, or `play.shortDescription` | 1200 bytes |
| `amazon.longDescription` | Amazon long description, or `play.fullDescription` | 4000 |
| `amazon.featureBullets` | Amazon product feature bullets, one per line | 10 lines |
| `amazon.keywords` | Amazon keywords, optional, or `keywords` | none |
| `amazon.releaseNotes` | Amazon release notes, for an update | 4000 |
| `microsoft.title` | Microsoft Store title, one of the names reserved in Partner Center | 255 |
| `microsoft.description` | Microsoft Store description | 10000 |
| `microsoft.shortDescription` | Microsoft Store short description, optional | 1000 |
| `microsoft.features` | Microsoft Store product features, one per line, optional | 20 lines of 200 |
| `microsoft.searchTerms` | Microsoft Store search terms, one per line, optional | 7 lines of 30 |
| `microsoft.releaseNotes` | Microsoft Store what's new, optional | 1500 |
| `linux.summary` | Linux summary, which software centers show under the app's name | none |
| `linux.description` | Linux description | none |
| `linux.genericName` | Linux generic name, which a menu shows with the app's, optional | none |
| `reviewNotes` | App Review notes, not translated | 4000 |
| `productReviewNote` | Every in-app product's App Review note, not translated | 4000 |
| `screenshot.<shot>.kicker`, `.headline`, `.subline`, `.checklist` | A screenshot's caption | none |
| `video.<kind>.kicker`, `.headline`, `.subline`, `.checklist` | A video's caption | none |
| `page.<page>.promotionalText` | A custom product page's promotional text | 170 |
| `page.<page>.screenshot.<shot>.kicker`, `.headline`, `.subline`, `.checklist` | A custom page's screenshot caption | none |
| `treatment.<treatment>.screenshot.<shot>.kicker`, `.headline`, `.subline`, `.checklist` | An experiment treatment's screenshot caption | none |

The source language's values always upload. A translation uploads once its
state is *translated*; a new one, or one that needs review, leaves App Store
Connect's value as it is. Changing a source value marks its translations as
needing review. A caption needs a headline in the source language; a caption
line without a translation shows the source language's, with a warning. A
caption's checklist holds one item per line, which a theme reads as
`caption.checklist`. Each key's comment says how to write it, and Xcode and
the review page show it.

The `play.` keys are part of the catalog only for a project with
`Project.play`, the `amazon.` keys for one with `Project.amazon`, and the
`microsoft.` keys for one with `Project.microsoft` and the `linux.` keys for
one with a `.linux` platform. The project writes the app's AppStream metadata
and desktop entry from them. An
`amazon.` key without a source language value sends the text of the key named
after it in every language, so a project already on Google Play has to write
the feature bullets alone. The App Store description never stands in, since
it links Apple's terms. Amazon counts its short description in UTF-8 bytes:
1200 is 1200 English characters or 400 Japanese ones. `metadata check` runs offline, so it fits in CI. It checks
every value against its store's cap, required links, untranslatable fields, unknown keys,
missing or unreviewed translations, and keywords that repeat each other or
the name.

## Review

`productpage review` serves a page on 127.0.0.1 and opens it. Its sidebar
lists:

- Copy: the product page, search keywords, the Google Play and Amazon
  listings, What's New one release at a time, and the App Review notes
- Screenshots: each platform's screenshots, each custom page with its
  promotional text and screenshots, and each experiment treatment
- Videos: the header and search videos with their captions
- Changes: every value changed since the last commit, the other locales
  with changes, and on request what differs from App Store Connect
- Checks: `metadata check`'s results, each linked to its value

The header picks the locale and counts the translations in each that need
review. Every value shows its length against its store's cap, and its
key's guidance on request. A translation sits beside the source language's
text, with Approve when it needs review. Comparing with the last commit or
with App Store Connect marks each value that differs and shows the
difference word by word.

Screenshots are framed when they are first shown, a platform in one locale
or one position across every locale. A screenshot that cannot be framed
names the capture it lacks. A video is marked out of date when its caption
or captures changed since it was rendered.

Edits save to the catalog at once, and an edited caption shows in its frame.
Changes made in Xcode or by an agent appear within two seconds. The address
names the locale, section and screenshot, so the back button and bookmarks
work. The page follows the system's light or dark appearance, fits a phone's
width, and makes no external requests.

## Custom product pages

A custom product page has its own screenshots, promotional text and search
keywords, for the people a particular link or ad sends.

```swift
customPages: [
    CustomPage("teams", name: "Teams", shots: ["shared", "roles", "free"], storeCaptions: ["free"],
               keywords: ["team", "shared"]),
]
```

Its shots are framed like the store's, on iPhone and iPad, with captions
under `page.teams.`; `storeCaptions` reuses the store's. A keyword is
assigned in each locale whose own keywords hold it, since App Store Connect
takes only terms from the live version's keywords. `pages push` finds a page
by `name` and creates it when it is missing. It leaves a page in review
alone, and puts changes to an approved page into a new version. Submitting
stays in App Store Connect.

## Product page optimization

An experiment shows up to three treatments of the product page's screenshots
to a share of its visitors, against the live page, which is the control. A
treatment's shots are framed like a custom page's, on iPhone and iPad, with
captions under `treatment.<key>.`; `storeCaptions` reuses the store's.

```swift
experiments: [
    Experiment("story", name: "Story set", trafficProportion: 50, treatments: [
        Treatment("story-a", name: "Story A", shots: ["trio", "guide", "free"], storeCaptions: ["free"]),
        Treatment("story-b", name: "Story B", shots: ["guide", "trio", "free"], storeCaptions: ["free"]),
    ]),
]
```

`trafficProportion` is the percent of visitors who see a treatment, 1 to 100,
shared evenly between the treatments. A treatment's key is unique in the
project, and `metadata check` refuses more than three treatments, a share
outside 1 to 100, repeated keys or names, and a store caption the store does
not have.

`experiments push` finds an experiment by `name` and creates it when it is
missing, then creates its treatments and, for each locale, a localization with
a screenshot set for iPhone and for iPad that holds exactly the framed shots.
App Store Connect starts a new localization with the control's screenshots,
which the same push replaces; a set of a display type the project does not
configure keeps the control's copy. Files App Store Connect already holds are
not uploaded again, and a changed
traffic proportion is written. `--experiments` names the ones to push by key.
It never starts an experiment, submits it for review or sets its state; that
stays in App Store Connect.

Only an experiment in `PREPARE_FOR_SUBMISSION`, `READY_FOR_REVIEW`, `REJECTED`
or `DEVELOPER_REJECTED`, with no start date, is edited. For any other, the
push stops with nothing written, and the experiment has to be stopped or
deleted in App Store Connect, or renamed in the project. App Store Connect
creates an experiment only for an app that has a live iOS version.

A treatment that leaves a locale or a display type undefined shows the
control there, while its visitors still count in the treatment's share. With
`--locales`, a push warns of each locale the treatment does not yet cover.

## Google Play

Every Google Play command works in one edit: a draft of the listing that
nothing outside the command sees until it is committed. A push reads the
listing in the edit, prints the plan, asks, makes every change in the
same edit, and commits it. A dry run, a refused plan, or a change that
fails deletes the edit, so the listing is either all of the plan or none
of it. Google Play reviews committed listing changes before they go live.
A Play Console set to send changes for review only from its Publishing
overview needs `GooglePlay(packageName:sendsForReview: false)`, and its
changes then wait there.

`play metadata push` writes the title, short description and full
description a language's catalog values hold. A changed field is patched
alone. A new language's listing is created only when all three are
translated, since Google Play takes no listing without them. Languages
the listing has and no configured locale maps to are reported, never
removed.

`play screenshots push` checks each framed image against Google Play's
rules first: PNG without alpha or JPEG, its slot's size, and up to 8 MB for
a screenshot. A slot holds up to eight screenshots, or one graphic.
Google Play shows a slot in upload order and cannot reorder it, so images
matching the framed files from the start, by SHA-256, are kept, and every
one from the first difference on is deleted and uploaded again.

`play status` opens an edit to read the tracks, the listings and the image
slots, prints them beside the catalog, and deletes the edit.

## Amazon Appstore

`Project.amazon` names the app by its package name, or by the App ID the
Developer Console shows under Additional information.

### The first version

Amazon's API takes an app once a version of it is live, so the first version
is filled in by hand from an export:

```bash
swift run --package-path Tools/ProductPage productpage amazon export build/amazon
```

```
build/amazon/en-US/
  description/
    display-title.txt  short-description.txt  long-description.txt
    product-feature-bullets.txt  keywords.txt  release-notes.txt
  fire-tablet/
    large-icon.png  small-icon.png  promotional-image.png  screenshots/
  fire-tv/
    app-icon.png  background-image.png  screenshots/
```

Each language has a folder, and each screenshot's number is its place in the
listing. The images are checked against Amazon's sizes, format and
transparency before anything is written. A language without all its required
copy is left out with a warning, and a warning names each image Amazon
requires that the project has no platform for. Exporting again replaces those
three folders in each language it writes.

### Updates

An app has one upcoming version, which the Developer Console and the API both
edit. A push changes the one there is, or starts one from the live version,
and leaves it for `amazon submit` or the Console to submit. A dry run, a
refused plan, or a change that fails deletes a version the push started. In a
version that was already there, changes made before the failure stay. Do not
edit the version in the Console while a push runs.

`amazon metadata push` writes the fields that differ and keeps the rest of
the listing. A language gets a new listing once its title, descriptions and
feature bullets are translated. Languages no configured locale maps to are
reported, never removed. Amazon refuses to submit an update without release
notes in every language, and a push warns of the languages that have none.

`amazon screenshots push` checks each image as the export does, then empties
each slot and uploads its images in order. Amazon's API gives an image an id
and no checksum, so every push uploads every image; `--platforms` and
`--locales` narrow it.

`amazon status` reads the upcoming version, so an app without one shows
nothing to compare. `amazon submit` has Amazon validate the version, prints
what is missing, or asks and submits everything in it, builds uploaded in the
Console included. Nothing can change the app until Amazon has reviewed it.

Uploading an APK and in-app items stay in the Developer Console.

## Microsoft Store

`Project.microsoft` names the app by the Store ID Partner Center shows under
Product identity:

```swift
microsoft: MicrosoftStore(storeID: "9NBLGGH4R315"),
```

Until a name is reserved there, `storeID: nil` frames and exports the listing.

Microsoft's API changes an app that has a submission, so the first one is made
in Partner Center, with its age ratings and packages. Its listings can come
from the catalog: choose Export listing on the submission, then

```bash
swift run --package-path Tools/ProductPage productpage microsoft export ~/Downloads/listing.csv build/microsoft
```

writes `listings.csv`, the exported file with each language's copy filled in,
beside the framed images. Import listings › Import folder in Partner Center
takes the folder. A language without a title and description is left out with a
warning, and so is a field the exported file has no row for.

`microsoft metadata push` and `microsoft screenshots push` plan against the
pending submission, or the published one when nothing is pending. Once the plan
is confirmed they start a submission if there is none, write the changes and
leave it pending for `microsoft submit` or Partner Center. A dry run and a
refusal start nothing, and a failure deletes a submission the push started. A
submission changed in Partner Center after the API made it can be finished only
there, and one Microsoft is certifying cannot be changed.

A metadata push writes the fields that differ and keeps the rest of the
submission: packages, prices, the fields the catalog has no copy for. Languages
the project does not have are reported, never removed. A screenshots push names
each image after what it was drawn from, so a slot that holds the same images
is left alone. The images go up in one archive, which replaces the one before:
it always holds every image the submission still waits for, from the cache of
the Mac that pushed them.

`microsoft submit` hands in everything in the pending submission, and waits
until Microsoft has taken it or says what is missing. Uploading packages, age
ratings and prices stay in Partner Center.

## Renders

Images of the app for somewhere other than the App Store, such as a website,
are renders: a scene, a component, or a screen a test puts up, on one
platform, under the file name the site expects.

```swift
renders: [
    Render("plans@yearly", .component(Component("plans", state: "yearly"), on: .iPhone)),
    Render("player@paused", .capture(Shot("player", variant: "paused"), on: .appleTV)),
    Render("home-screen", .test("AppUITests/RenderUITests/testRenders", scene: Shot("homeScreen"), on: .appleTV)),
]
```

`screenshots capture` takes them in the primary locale beside the store's
captures. `export` copies them to `renders/<platform>/<name>.png`, each
platform under its id: `renders/ios/`, `renders/android/`,
`renders/androidtv/`.

## The product catalogue

An app whose server defines what it sells prints the catalogue from a
command, which `ProductSource.command` runs at the repository root:

```json
{
  "subscriptionGroups": [{
    "referenceName": "Example Plus",
    "localizations": {"en": {"name": "Example Plus"}},
    "subscriptions": [{
      "productID": "com.example.plus.monthly",
      "referenceName": "Plus Monthly",
      "level": 1,
      "period": "P1M",
      "price": "4.99",
      "localizations": {"en": {"name": "Plus", "description": "Everything, every month."}}
    }]
  }]
}
```

An app whose products nothing else defines holds the same catalogue as Swift
values with `ProductSource.catalogue(ProductCatalogue(...))`.

- `period` is `P1W`, `P1M`, `P2M`, `P3M`, `P6M` or `P1Y`.
- `price` is the customer price in the base territory, `USA` unless
  `Products.baseTerritory` says otherwise. Every other territory gets Apple's
  equalised price.
- One-time purchases sit beside the groups under `inAppPurchases`, each with
  a `kind` (`NON_CONSUMABLE`, `CONSUMABLE` or `NON_RENEWING_SUBSCRIPTION`), a
  `price` and localizations.
- `"familySharable": true` turns on Family Sharing. App Store Connect never
  turns it off again, so a catalogue that drops it gets a warning.
- `"introductoryOffer": {"duration": "ONE_WEEK"}` gives new subscribers a
  free trial of that length in every territory, and writes it to the StoreKit
  file. Free trials are the only kind. An offer of another kind or length is
  replaced, and offers App Store Connect has without one in the catalogue are
  reported, not removed.
- Products App Store Connect has and the catalogue does not are reported,
  never removed.

## TestFlight builds

`Project.builds` archives the app from `xcode` in Release, signed
automatically with the API key, which needs App Manager access. `builds
upload` reads the highest build number App Store Connect has on any platform,
shows a plan with the next one, and asks. It then archives the
platforms one after another, and uploads them all at once after the last, so
a platform that fails to build or a failed `afterArchive` command uploads
nothing. Archives go to
`~/Library/Developer/Xcode/Archives`, where the Organizer lists them.

```swift
builds: Builds(
    platforms: [.iOS, .tvOS, .macOS],
    numbering: .minor,
    audience: .internalOnly,
    afterArchive: ["sentry-cli debug-files upload --wait \"$PRODUCTPAGE_ARCHIVE\""]
)
```

- `platforms` defaults to the product page's App Store platforms.
- `numbering: .next` takes one more than the highest build, 88 after 87.
  `.minor` takes the next minor number, 88.1 after 88, for an app that CI
  also uploads with whole numbers, such as Xcode Cloud; CI's next build, 89,
  still sorts above it.
- `audience: .internalOnly`, the default, offers the build to internal
  testers only, and App Store Connect never offers it for review.
  `.everyone` also allows external testing and App Store submission.
- `afterArchive` commands run at the repository root after each archive,
  with its path in `PRODUCTPAGE_ARCHIVE`, while the next platform archives.

The number is passed to `xcodebuild` as `CURRENT_PROJECT_VERSION`, so the
app's and its extensions' `CFBundleVersion` must come from
`$(CURRENT_PROJECT_VERSION)`. An archive that carries another number stops the
run before anything uploads.

## The cache

```
~/Library/Caches/ProductPageKit/<bundle id>/
  derived/      one DerivedData for every platform
  raw/          the latest capture of each shot
  review/       the latest App Review screenshots
  components/   the latest component exports
  framed/       framed screenshots, named by what was drawn into them
  videos/       rendered videos, likewise
  microsoft/    the images a pending Microsoft Store submission waits for
  ledger/       what each capture was taken from, to keep the unchanged ones
  logs/         xcodebuild's and capture commands' output from the latest run
```

Every run deletes what nothing configured needs any more. `cache prune`
also deletes the build and its logs, which the next run makes again.

## Developing

```bash
swift test
```

Unit tests cover the catalog, validation, the product catalogue, the StoreKit
file, token signing, the stores' clients, the other stores'
languages, limits and image rules, the control protocol, the director, the capture plan, text
layout, and the bezels and a sample theme against golden images. After a deliberate change to how something draws,
`PRODUCTPAGE_RECORD_GOLDEN=1 swift test` records them again.

Integration tests run every command, and the review server over HTTP,
against an in-memory App Store Connect, Google Play, Amazon Appstore and
Microsoft Store.
They also capture
`Fixtures/SampleApp` on iPhone and Apple TV simulators and on the Mac, then
frame and render it, check that a Release build of the app contains none of
ProductPageKit, and archive it for the Mac as a numbered build. When the Mac
has an Android Virtual Device, they build `Fixtures/SampleAndroidApp` with
the SDK's own tools and capture it on the first phone AVD, and on the first
TV AVD when there is one. The Mac capture needs Screen Recording permission for the
terminal and the screen unlocked.

An opt-in live test reads a real app and writes nothing:

```bash
PRODUCTPAGE_LIVE_ASC=1 PRODUCTPAGE_LIVE_BUNDLE_ID=com.example.app \
  ASC_ISSUER_ID=… ASC_KEY_ID=… ASC_KEY_PATH=… swift test --filter LiveTests
```

The App Store Connect client is generated from Apple's OpenAPI document with
swift-openapi-generator, filtered to the operations the package calls. To
move to a new version of the document, download Apple's
[specification](https://developer.apple.com/sample-code/app-store-connect/app-store-connect-openapi-specification.zip),
then run:

```bash
swift Scripts/vendor-openapi.swift path/to/openapi.oas.json
```

The script explains each change it makes to Apple's document. A new
operation goes into `Sources/ProductPageKitASC/openapi-generator-config.yaml`
in the same commit as the code that calls it.

## License

MIT with the Commons Clause. You may use, change and ship ProductPageKit in
any app, open or closed source, commercial or not. You may not sell it, or a
product or service whose value comes entirely or substantially from it. See
[LICENSE](LICENSE).
