public import CoreGraphics
import Foundation

/// A store the product page is published to.
public enum Store: String, CaseIterable, Sendable {
    case appStore
    case googlePlay
    case amazonAppstore

    /// Who enforces its rules, as problems name it.
    public var name: String {
        switch self {
        case .appStore: "App Store Connect"
        case .googlePlay: "Google Play"
        case .amazonAppstore: "Amazon Appstore"
        }
    }
}

/// An image slot of a Google Play listing, by the Publishing API's name for
/// it: each is a list per language, shown in upload order.
public enum PlayImageType: String, CaseIterable, ImageSlot {
    case phoneScreenshots
    case sevenInchScreenshots
    case tenInchScreenshots
    case tvScreenshots
    case wearScreenshots
    case featureGraphic
    case tvBanner

    public var store: Store { .googlePlay }
    public var minimumImages: Int { 1 }

    public var maximumImages: Int {
        switch self {
        case .featureGraphic, .tvBanner: 1
        default: 8
        }
    }

    public var maximumBytes: Int? {
        switch self {
        case .featureGraphic, .tvBanner: nil
        default: 8 << 20
        }
    }

    public var encoding: ImageEncoding { .opaque }

    public var canvas: CGSize {
        switch self {
        case .phoneScreenshots: CGSize(width: 1080, height: 1920)
        case .sevenInchScreenshots: CGSize(width: 1920, height: 1080)
        case .tenInchScreenshots: CGSize(width: 2560, height: 1440)
        case .tvScreenshots: CGSize(width: 1920, height: 1080)
        case .wearScreenshots: CGSize(width: 454, height: 454)
        case .featureGraphic: CGSize(width: 1024, height: 500)
        case .tvBanner: CGSize(width: 1280, height: 720)
        }
    }

    /// Phone and tablet screenshots are 16:9 or 9:16 with each side 320 to 3840
    /// pixels; Wear's are square, 384 to 3840; TV screenshots are 1920 × 1080
    /// or 3840 × 2160; the feature graphic is 1024 × 500 and the TV banner
    /// 1280 × 720.
    public func accepts(_ size: CGSize) -> Bool {
        let width = Int(size.width), height = Int(size.height)
        guard CGFloat(width) == size.width, CGFloat(height) == size.height else { return false }
        switch self {
        case .phoneScreenshots, .sevenInchScreenshots, .tenInchScreenshots:
            return (320...3840).contains(width) && (320...3840).contains(height)
                && (width * 9 == height * 16 || width * 16 == height * 9)
        case .wearScreenshots:
            return width == height && (384...3840).contains(width)
        case .tvScreenshots:
            return (width, height) == (1920, 1080) || (width, height) == (3840, 2160)
        case .featureGraphic:
            return (width, height) == (1024, 500)
        case .tvBanner:
            return (width, height) == (1280, 720)
        }
    }

    public var sizeRule: String {
        switch self {
        case .phoneScreenshots, .sevenInchScreenshots, .tenInchScreenshots: "16:9 or 9:16, each side 320 to 3840 pixels"
        case .wearScreenshots: "square, 384 to 3840 pixels a side"
        case .tvScreenshots: "1920 × 1080 or 3840 × 2160"
        case .featureGraphic: "1024 × 500"
        case .tvBanner: "1280 × 720"
        }
    }
}

/// An image slot of an Amazon Appstore listing, by the App Submission API's
/// name for it: each is a list per language, shown in upload order. The
/// Feature Rotator's slots are left out, which only advertisers fill.
public enum AmazonImageType: String, CaseIterable, ImageSlot {
    case tabletScreenshots = "screenshots"
    case largeIcon = "large-icons"
    case smallIcon = "small-icons"
    case promotionalImage = "promo-images"
    case fireTVScreenshots = "firetv-screenshots"
    case fireTVIcon = "firetv-icons"
    case fireTVBackground = "firetv-backgrounds"

    public var store: Store { .amazonAppstore }

    public var minimumImages: Int { holdsOne ? 1 : 3 }
    public var maximumImages: Int { holdsOne ? 1 : 10 }
    public var maximumBytes: Int? { nil }

    /// Whether an upload replaces the image there rather than adding to it.
    public var holdsOne: Bool {
        switch self {
        case .tabletScreenshots, .fireTVScreenshots: false
        default: true
        }
    }

    public var encoding: ImageEncoding {
        switch self {
        case .largeIcon, .smallIcon: .transparentPNG
        case .fireTVIcon: .opaquePNG
        default: .opaque
        }
    }

    /// The largest size it takes, as `sizes` lists it first.
    public var canvas: CGSize { sizes[0] }

    /// A tablet's screenshots are landscape or portrait; every other image
    /// is taken as listed.
    public func accepts(_ size: CGSize) -> Bool {
        sizes.contains(size) || self == .tabletScreenshots && sizes.contains(CGSize(width: size.height, height: size.width))
    }

    public var sizeRule: String {
        sizes.map { "\(Int($0.width)) × \(Int($0.height))" }.formatted(.list(type: .or).locale(Locale(identifier: "en_US")))
            + (self == .tabletScreenshots ? ", either way up" : "")
    }

    private var sizes: [CGSize] {
        switch self {
        case .tabletScreenshots:
            [CGSize(width: 2560, height: 1600), CGSize(width: 1920, height: 1200), CGSize(width: 1920, height: 1080),
             CGSize(width: 1280, height: 800), CGSize(width: 1280, height: 720), CGSize(width: 1024, height: 600),
             CGSize(width: 800, height: 480)]
        case .largeIcon: [CGSize(width: 512, height: 512)]
        case .smallIcon: [CGSize(width: 114, height: 114)]
        case .promotionalImage: [CGSize(width: 1024, height: 500)]
        case .fireTVScreenshots, .fireTVBackground: [CGSize(width: 1920, height: 1080)]
        case .fireTVIcon: [CGSize(width: 1280, height: 720)]
        }
    }
}
