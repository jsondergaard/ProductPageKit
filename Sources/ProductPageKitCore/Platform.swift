public import CoreGraphics
public import ProductPageKitFrames

/// An App Store Connect platform: the one an `appStoreVersion` belongs to.
public enum StorePlatform: String, CaseIterable, Sendable {
    case iOS = "IOS"
    case macOS = "MAC_OS"
    case tvOS = "TV_OS"
    case visionOS = "VISION_OS"

    public var name: String {
        switch self {
        case .iOS: "iOS"
        case .macOS: "macOS"
        case .tvOS: "tvOS"
        case .visionOS: "visionOS"
        }
    }

    /// The platform's name on the command line and in file names: `ios`,
    /// `macos`.
    public var key: String { rawValue.lowercased().replacingOccurrences(of: "_", with: "") }
}

/// A device the product page shows screenshots for, or a graphic a store
/// lists beside them, the scenes captured on it in store order, and where
/// they are captured.
public struct Platform: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case iPhone = "ios"
        case iPad = "ipad"
        /// The foldable iPhone, opened flat and captured on its inner
        /// display, which is landscape.
        case iPhoneDuo = "duo"
        /// Apple Watch Ultra's screen, which App Store Connect shows on the
        /// iOS product page for an app that carries a watch app.
        case appleWatch = "watch"
        case mac = "macos"
        case appleTV = "tvos"
        case androidPhone = "android"
        case androidTablet7 = "android7"
        case androidTablet10 = "android10"
        case androidTV = "androidtv"
        case wear = "wear"
        /// Google Play's 1024 × 500 banner across the top of the listing.
        case featureGraphic = "feature"
        /// The 1280 × 720 tile Android TV's home screen shows.
        case tvBanner = "tvbanner"
        case fireTV = "firetv"
        /// The 1280 × 720 tile Fire TV shows the app as.
        case fireTVIcon = "firetvicon"
        /// The picture behind the app's page on Fire TV.
        case fireTVBackground = "firetvbackground"
        /// The Amazon listing's screenshots for tablets and its website.
        case fireTablet = "firetablet"
        case amazonLargeIcon = "amazonicon"
        case amazonSmallIcon = "amazonsmallicon"
        /// The 1024 × 500 image Amazon promotes the app with.
        case amazonPromo = "amazonpromo"
        /// The desktop app on Windows, whose window is the whole screenshot.
        case windows = "windows"
        /// The 300 × 300 tile the Microsoft Store shows the app as.
        case microsoftIcon = "microsofticon"
        /// The desktop app on Linux, whose window is the whole screenshot.
        case linux = "linux"

        public var name: String {
            switch self {
            case .iPhone: "iPhone 6.9\""
            case .iPad: "iPad 13\""
            case .iPhoneDuo: "iPhone Duo"
            case .appleWatch: "Apple Watch"
            case .mac: "Mac"
            case .appleTV: "Apple TV"
            case .androidPhone: "Android phone"
            case .androidTablet7: "Android 7\" tablet"
            case .androidTablet10: "Android 10\" tablet"
            case .androidTV: "Android TV"
            case .wear: "Wear OS"
            case .featureGraphic: "feature graphic"
            case .tvBanner: "TV banner"
            case .fireTV: "Fire TV"
            case .fireTVIcon: "Fire TV icon"
            case .fireTVBackground: "Fire TV background"
            case .fireTablet: "Fire tablet"
            case .amazonLargeIcon: "Amazon large icon"
            case .amazonSmallIcon: "Amazon small icon"
            case .amazonPromo: "Amazon promotional image"
            case .windows: "Windows"
            case .microsoftIcon: "Microsoft Store icon"
            case .linux: "Linux"
            }
        }

        public var store: Store { slot?.store ?? .appStore }

        /// The App Store version its screenshots go on, or nil for another
        /// store.
        public var storePlatform: StorePlatform? {
            switch self {
            case .iPhone, .iPad, .iPhoneDuo, .appleWatch: .iOS
            case .mac: .macOS
            case .appleTV: .tvOS
            default: nil
            }
        }

        /// The screenshot set App Store Connect files the screenshots under,
        /// or nil for another store.
        /// iPhone is 6.9": the API tops out at `APP_IPHONE_67`, which is the
        /// slot App Store Connect labels "6.9-inch Display" and which takes
        /// 1320 × 2868. iPhone Duo's is missing from Apple's OpenAPI
        /// document; the API takes `APP_IPHONE_DUO`, for both displays.
        /// Apple Watch is `APP_WATCH_ULTRA`, the largest watch screen, which
        /// App Store Connect scales the smaller watches from.
        public var displayType: String? {
            switch self {
            case .iPhone: "APP_IPHONE_67"
            case .iPad: "APP_IPAD_PRO_3GEN_129"
            case .iPhoneDuo: "APP_IPHONE_DUO"
            case .appleWatch: "APP_WATCH_ULTRA"
            case .mac: "APP_DESKTOP"
            case .appleTV: "APP_APPLE_TV"
            default: nil
            }
        }

        /// The Google Play listing's image slot, or nil for another store.
        public var playImageType: PlayImageType? {
            switch self {
            case .androidPhone: .phoneScreenshots
            case .androidTablet7: .sevenInchScreenshots
            case .androidTablet10: .tenInchScreenshots
            case .androidTV: .tvScreenshots
            case .wear: .wearScreenshots
            case .featureGraphic: .featureGraphic
            case .tvBanner: .tvBanner
            default: nil
            }
        }

        /// The Amazon Appstore listing's image slot, or nil for another
        /// store.
        public var amazonImageType: AmazonImageType? {
            switch self {
            case .fireTV: .fireTVScreenshots
            case .fireTVIcon: .fireTVIcon
            case .fireTVBackground: .fireTVBackground
            case .fireTablet: .tabletScreenshots
            case .amazonLargeIcon: .largeIcon
            case .amazonSmallIcon: .smallIcon
            case .amazonPromo: .promotionalImage
            default: nil
            }
        }

        /// The Microsoft Store listing's image slot, or nil for another store.
        public var microsoftImageType: MicrosoftImageType? {
            switch self {
            case .windows: .screenshots
            case .microsoftIcon: .icon
            default: nil
            }
        }

        /// The AppStream metadata's image slot, or nil for a store.
        public var appStreamImageType: AppStreamImageType? { self == .linux ? .screenshots : nil }

        /// The listing's image slot, or nil for the App Store, whose
        /// screenshot sets go by `displayType`.
        public var slot: (any ImageSlot)? { playImageType ?? amazonImageType ?? microsoftImageType ?? appStreamImageType }

        /// Whether a frame has words, from the catalog. The app's icons and
        /// the picture behind its page on Fire TV have none, nor do Windows
        /// and Linux screenshots, which Microsoft and Flathub ask to show the
        /// app alone.
        public var showsCaption: Bool {
            switch self {
            case .fireTVIcon, .fireTVBackground, .amazonLargeIcon, .amazonSmallIcon, .windows, .microsoftIcon, .linux: false
            default: true
            }
        }

        /// The canvas a theme frames on: for the App Store the largest size
        /// the display type takes, which App Store Connect scales the
        /// smaller devices from; for another store its slot's `canvas`.
        public var screenshotSize: CGSize { slot?.canvas ?? appStoreSizes[0] }

        /// Whether the store takes a screenshot of `size` for this platform.
        public func accepts(_ size: CGSize) -> Bool {
            slot?.accepts(size) ?? appStoreSizes.contains(size)
        }

        /// Every size an App Store display type takes, portrait and
        /// landscape.
        var appStoreSizes: [CGSize] {
            let sizes: [CGSize] = switch self {
            case .iPhone: [CGSize(width: 1320, height: 2868), CGSize(width: 1290, height: 2796), CGSize(width: 1260, height: 2736)]
            case .iPad: [CGSize(width: 2064, height: 2752), CGSize(width: 2048, height: 2732)]
            // The inner display, then the outer.
            case .iPhoneDuo: [CGSize(width: 2853, height: 2007), CGSize(width: 2034, height: 1398)]
            // Ultra 3 and later, then Ultra and Ultra 2. Portrait only.
            case .appleWatch: [CGSize(width: 422, height: 514), CGSize(width: 410, height: 502)]
            case .mac: [CGSize(width: 2880, height: 1800), CGSize(width: 2560, height: 1600), CGSize(width: 1440, height: 900),
                        CGSize(width: 1280, height: 800)]
            case .appleTV: [CGSize(width: 3840, height: 2160), CGSize(width: 1920, height: 1080)]
            default: []
            }
            return switch self {
            case .iPhone, .iPad, .iPhoneDuo: sizes + sizes.map { CGSize(width: $0.height, height: $0.width) }
            default: sizes
            }
        }

        /// Screenshots its store takes per set.
        public var maximumShots: Int { slot?.maximumImages ?? Self.appStoreShots }
        /// The fewest its store takes in a set that has any.
        public var minimumShots: Int { slot?.minimumImages ?? 1 }

        /// Screenshots an App Store set takes, a custom page's and a
        /// treatment's too.
        public static let appStoreShots = 10

        /// The device drawn around its captures, or nil for a graphic, which
        /// shows no device of its own.
        public var bezel: DeviceBezel.Model? {
            switch self {
            case .iPhone: .iPhone
            case .iPad: .iPad
            case .iPhoneDuo: .iPhoneDuo
            case .appleWatch: .appleWatch
            // Each is a window.
            case .mac, .windows, .linux: .mac
            case .appleTV: .appleTV
            case .androidPhone: .androidPhone
            case .androidTablet7, .androidTablet10, .fireTablet: .androidTablet
            case .androidTV, .fireTV: .androidTV
            case .wear: .wear
            case .featureGraphic, .tvBanner, .fireTVIcon, .fireTVBackground, .amazonLargeIcon, .amazonSmallIcon, .amazonPromo,
                 .microsoftIcon: nil
            }
        }
    }

    public enum Capture: Sendable {
        /// A simulator running `app`, or the project's scheme and app when
        /// it is nil.
        case simulator(SimulatorDevice, app: XcodeApp? = nil)
        /// The Mac app's window, at this content size in points.
        case window(CGSize?)
        /// An Android emulator or device, driven over adb, running `app`, or
        /// `Project.android` when it is nil.
        case android(AndroidDevice, app: AndroidApp?)
        /// Wherever a command of the project's takes them.
        case command(CaptureCommand)
        /// Nothing: a graphic a theme draws from other platforms' captures.
        case drawn
        /// Nothing: its shots are framed as the theme frames them on another
        /// platform, from that platform's captures, at this one's size.
        case like(Kind)

        /// Whether a run takes captures of the platform.
        public var isTaken: Bool {
            switch self {
            case .simulator, .window, .android, .command: true
            case .drawn, .like: false
            }
        }
    }

    public let kind: Kind
    public var shots: [Shot]
    public let capture: Capture

    /// The simulator's own app, such as a watch app built by a scheme of its
    /// own under a bundle id of its own. Nil for the project's.
    public var xcodeApp: XcodeApp? {
        guard case .simulator(_, let app) = capture else { return nil }
        return app
    }

    public static func iPhone(device: SimulatorDevice = .largest, shots: [Shot] = []) -> Platform {
        Platform(kind: .iPhone, shots: shots, capture: .simulator(device))
    }

    public static func iPad(device: SimulatorDevice = .largest, shots: [Shot] = []) -> Platform {
        Platform(kind: .iPad, shots: shots, capture: .simulator(device))
    }

    public static func iPhoneDuo(device: SimulatorDevice = .largest, shots: [Shot] = []) -> Platform {
        Platform(kind: .iPhoneDuo, shots: shots, capture: .simulator(device))
    }

    /// - Parameter app: the watch app's scheme and bundle id. The watch app
    ///   links `ProductPageKitCapture` and directs its scenes as a phone app
    ///   does.
    public static func appleWatch(_ app: XcodeApp, device: SimulatorDevice = .largest, shots: [Shot] = []) -> Platform {
        Platform(kind: .appleWatch, shots: shots, capture: .simulator(device, app: app))
    }

    public static func appleTV(device: SimulatorDevice = .largest, shots: [Shot] = []) -> Platform {
        Platform(kind: .appleTV, shots: shots, capture: .simulator(device))
    }

    /// - Parameter window: the window's content size, in points. A Mac
    ///   captures at twice that in pixels.
    public static func mac(window: CGSize? = nil, shots: [Shot] = []) -> Platform {
        Platform(kind: .mac, shots: shots, capture: .window(window))
    }

    public static func androidPhone(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .androidPhone, shots: shots, capture: .android(device, app: app))
    }

    public static func androidTablet7(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .androidTablet7, shots: shots, capture: .android(device, app: app))
    }

    public static func androidTablet10(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .androidTablet10, shots: shots, capture: .android(device, app: app))
    }

    public static func androidTV(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .androidTV, shots: shots, capture: .android(device, app: app))
    }

    public static func wear(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .wear, shots: shots, capture: .android(device, app: app))
    }

    /// Google Play's feature graphic, which the theme draws as `shot` from
    /// what its `sources(for:)` lists.
    public static func featureGraphic(_ shot: Shot = "featureGraphic") -> Platform {
        Platform(kind: .featureGraphic, shots: [shot], capture: .drawn)
    }

    /// Android TV's banner, which the theme draws as `shot` from what its
    /// `sources(for:)` lists.
    public static func tvBanner(_ shot: Shot = "tvBanner") -> Platform {
        Platform(kind: .tvBanner, shots: [shot], capture: .drawn)
    }

    /// Fire TV screenshots, captured on `device`.
    public static func fireTV(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .fireTV, shots: shots, capture: .android(device, app: app))
    }

    /// Fire TV screenshots framed as the theme frames `shots` on `platform`,
    /// such as `.androidTV`, from its captures.
    public static func fireTV(like platform: Kind, shots: [Shot]) -> Platform {
        Platform(kind: .fireTV, shots: shots, capture: .like(platform))
    }

    /// The listing's screenshots for tablets, captured on `device`.
    public static func fireTablet(_ device: AndroidDevice, shots: [Shot] = [], app: AndroidApp? = nil) -> Platform {
        Platform(kind: .fireTablet, shots: shots, capture: .android(device, app: app))
    }

    /// The listing's screenshots for tablets, framed as the theme frames
    /// `shots` on `platform`, such as `.androidTablet10`, from its captures.
    public static func fireTablet(like platform: Kind, shots: [Shot]) -> Platform {
        Platform(kind: .fireTablet, shots: shots, capture: .like(platform))
    }

    /// Fire TV's icon, which the theme draws as `shot` without a caption. Its
    /// main art belongs in the 882 × 448 at its centre, which Fire TV's
    /// badges leave clear.
    public static func fireTVIcon(_ shot: Shot = "fireTVIcon") -> Platform {
        Platform(kind: .fireTVIcon, shots: [shot], capture: .drawn)
    }

    /// Fire TV's icon, framed as the theme frames `shot` on `platform`, such
    /// as `.tvBanner`, caption included.
    public static func fireTVIcon(like platform: Kind, _ shot: Shot) -> Platform {
        Platform(kind: .fireTVIcon, shots: [shot], capture: .like(platform))
    }

    /// Fire TV's background, which the theme draws as `shot` without a
    /// caption. Fire TV clips and covers what is outside its 1214 × 830 safe
    /// area, and the main subject belongs on the right.
    public static func fireTVBackground(_ shot: Shot = "fireTVBackground") -> Platform {
        Platform(kind: .fireTVBackground, shots: [shot], capture: .drawn)
    }

    /// The app's 512 × 512 icon, which the theme draws as `shot` without a
    /// caption.
    public static func amazonLargeIcon(_ shot: Shot = "amazonIcon") -> Platform {
        Platform(kind: .amazonLargeIcon, shots: [shot], capture: .drawn)
    }

    /// The app's 114 × 114 icon, which the theme draws as `shot` without a
    /// caption.
    public static func amazonSmallIcon(_ shot: Shot = "amazonIcon") -> Platform {
        Platform(kind: .amazonSmallIcon, shots: [shot], capture: .drawn)
    }

    /// Amazon's promotional image, which the theme draws as `shot`.
    public static func amazonPromo(_ shot: Shot = "amazonPromo") -> Platform {
        Platform(kind: .amazonPromo, shots: [shot], capture: .drawn)
    }

    /// Amazon's promotional image, framed as the theme frames `shot` on
    /// `platform`, such as `.featureGraphic`, which is the same size.
    public static func amazonPromo(like platform: Kind, _ shot: Shot) -> Platform {
        Platform(kind: .amazonPromo, shots: [shot], capture: .like(platform))
    }

    /// The desktop app on Windows, captured by `command`.
    public static func windows(_ command: CaptureCommand, shots: [Shot] = []) -> Platform {
        Platform(kind: .windows, shots: shots, capture: .command(command))
    }

    /// The Microsoft Store's icon, which the theme draws as `shot` without a
    /// caption.
    public static func microsoftIcon(_ shot: Shot = "microsoftIcon") -> Platform {
        Platform(kind: .microsoftIcon, shots: [shot], capture: .drawn)
    }

    /// The desktop app on Linux, captured by `command`.
    public static func linux(_ command: CaptureCommand, shots: [Shot] = []) -> Platform {
        Platform(kind: .linux, shots: shots, capture: .command(command))
    }

    /// The folder its screenshots live in, and its name on the command line.
    public var id: String { kind.rawValue }
    public var name: String { kind.name }
    public var storePlatform: StorePlatform? { kind.storePlatform }
    public var store: Store { kind.store }

    func problems() -> [String] {
        var problems = shotProblems(owner: name, limit: kind.maximumShots, store: kind.store)
        if !shots.isEmpty, shots.count < kind.minimumShots {
            problems.append("\(name) lists \(counted(shots.count, "shot")), and \(kind.store.name) takes no fewer than \(kind.minimumShots)")
        }
        if case .window(let size) = capture, !shots.isEmpty {
            if let size {
                if size.width <= 0 || size.height <= 0 { problems.append("\(name) has an empty window size") }
            } else {
                problems.append("\(name) has shots and no window size")
            }
        }
        if case .android(let device, _) = capture, device.name.isEmpty {
            problems.append("\(name) names no Android emulator or device")
        }
        if case .command(let command) = capture, command.run.isEmpty { problems.append("\(name) names no command that captures it") }
        if let app = xcodeApp, app.scheme.isEmpty || app.bundleID.isEmpty {
            problems.append("\(name) names no scheme or bundle id for its app")
        }
        return problems
    }
}

/// An app in the project's Xcode container other than the project's own: its
/// scheme, and the bundle id the app it builds installs as.
public struct XcodeApp: Hashable, Sendable {
    public var scheme: String
    public var bundleID: String

    public init(scheme: String, bundleID: String) {
        self.scheme = scheme
        self.bundleID = bundleID
    }
}

/// A command of the project's that captures a platform ProductPageKit does
/// not drive itself, such as an app on another machine.
///
/// It runs once for everything a run takes, at the repository root, with
/// `PRODUCTPAGE_REQUEST` naming a JSON file (`CaptureCommand.Request`) and
/// `PRODUCTPAGE_CAPTURES` the folder it leaves `<locale code>/<file>` in for
/// each scene. The project's capture files are served on this Mac meanwhile.
public struct CaptureCommand: Hashable, Sendable {
    /// The shell command.
    public var run: String
    /// A shell command that prints what changes when the app does, such as a
    /// digest of its sources. A capture is kept while it prints the same;
    /// nil takes every capture each time.
    public var version: String?
    /// The size of a capture in pixels, or the store's own when nil.
    public var size: CGSize?

    public init(run: String, version: String? = nil, size: CGSize? = nil) {
        self.run = run
        self.version = version
        self.size = size
    }

    /// What a run asks the command for.
    public struct Request: Codable, Equatable, Sendable {
        public struct Scene: Codable, Equatable, Sendable {
            public let scene: String
            public let variant: String?
            /// The PNG's name.
            public let file: String
        }

        public struct Locale: Codable, Equatable, Sendable {
            /// The folder its captures go in.
            public let code: String
            /// The language the app runs in.
            public let app: String
            public let scenes: [Scene]
        }

        public let platform: String
        /// In pixels.
        public let width: Int
        public let height: Int
        /// `light` or `dark`.
        public let appearance: String
        /// The port on this Mac the project's capture files are served on.
        public let filesPort: UInt16?
        public let locales: [Locale]

        public init(_ platform: Platform, size: CGSize, appearance: Appearance, filesPort: UInt16?,
                    locales: [(locale: StoreLocale, shots: [Shot])]) {
            self.platform = platform.id
            width = Int(size.width)
            height = Int(size.height)
            self.appearance = appearance.rawValue
            self.filesPort = filesPort
            self.locales = locales.map { locale, shots in
                Locale(code: locale.code, app: locale.app, scenes: shots.map { shot in
                    Scene(scene: shot.scene, variant: shot.variant, file: platform.fileName(for: shot) + ".png")
                })
            }
        }
    }
}

/// The Android emulator or device a platform is captured on.
public enum AndroidDevice: Hashable, Sendable, CustomStringConvertible {
    /// An Android Virtual Device by name, booted for the run when it is not
    /// running already.
    case emulator(String)
    /// A device or running emulator by its adb serial.
    case device(String)

    public var name: String {
        switch self {
        case .emulator(let name), .device(let name): name
        }
    }

    public var description: String {
        switch self {
        case .emulator(let name): "the emulator \(name)"
        case .device(let serial): "the device \(serial)"
        }
    }
}

extension Platform.Capture: CustomStringConvertible {
    public var description: String {
        switch self {
        case .simulator: "on a simulator"
        case .window: "in a Mac window"
        case .android(let device, _): "on \(device)"
        case .command(let command): "by `\(command.run)`"
        case .drawn: "by a theme alone"
        case .like(let kind): "as the \(kind.name) is"
        }
    }
}

/// The simulator a platform is captured on.
public enum SimulatorDevice: Hashable, Sendable {
    /// The largest screen in the newest runtime: the size App Store Connect
    /// shows, which every smaller one is scaled from.
    case largest
    /// A device type by name, such as "iPhone 18 Pro Max".
    case named(String)
}

/// A scene to capture, and the variant it is shown with. A string literal is a
/// scene without a variant.
public struct Shot: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let scene: String
    public let variant: String?

    public init(_ scene: String, variant: String? = nil) {
        self.scene = scene
        self.variant = variant
    }

    public init(stringLiteral scene: String) {
        self.init(scene)
    }

    /// `library-pro` for a variant, the scene alone otherwise.
    public var name: String { variant.map { "\(scene)-\($0)" } ?? scene }

    public var description: String { variant.map { "\(scene) (\($0))" } ?? scene }
}
