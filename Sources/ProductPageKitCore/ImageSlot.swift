public import CoreGraphics
public import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image slot of a store's listing, and what the store takes in it.
public protocol ImageSlot: Sendable {
    var store: Store { get }
    /// The fewest images the store takes in the slot once it has any.
    var minimumImages: Int { get }
    /// Images the slot holds.
    var maximumImages: Int { get }
    /// The largest file the store takes, or nil where its help names none.
    var maximumBytes: Int? { get }
    var encoding: ImageEncoding { get }
    /// The size a theme draws it at unless it says otherwise.
    var canvas: CGSize { get }
    /// Whether the store takes an image of `size` in this slot.
    func accepts(_ size: CGSize) -> Bool
    /// The sizes `accepts` takes, as a problem quotes them.
    var sizeRule: String { get }
}

/// The files a store takes in an image slot.
public enum ImageEncoding: Sendable {
    /// JPEG, or PNG without an alpha channel.
    case opaque
    /// PNG, with an alpha channel or without.
    case png
    /// PNG without an alpha channel.
    case opaquePNG
    /// PNG with an alpha channel.
    case transparentPNG

    public var isOpaque: Bool { self == .opaque || self == .opaquePNG }
    /// Whether PNG is the only format taken.
    public var isPNG: Bool { self != .opaque }
}

extension ImageSlot {
    /// Why the store would refuse `image` in this slot, or nothing: its
    /// format, its alpha channel, its size in pixels and in bytes.
    public func problems(_ image: ImageFacts) -> [String] {
        var problems: [String] = []
        switch image.format {
        case .png where image.hasAlpha && encoding.isOpaque:
            problems.append("is a PNG with an alpha channel, and \(store.name) takes 24-bit PNG without one")
        case .png where !image.hasAlpha && encoding == .transparentPNG:
            problems.append("is a PNG without an alpha channel, and \(store.name) takes a transparent PNG")
        case .jpeg where encoding.isPNG:
            problems.append("is a JPEG, and \(store.name) takes PNG alone")
        case .png, .jpeg:
            break
        case .other:
            problems.append("is neither PNG nor JPEG")
        }
        if !accepts(image.size) {
            problems.append("is \(Int(image.size.width)) × \(Int(image.size.height)), and \(store.name) takes \(sizeRule)")
        }
        if let maximumBytes, image.bytes > maximumBytes {
            problems.append("is \(image.bytes >> 20) MB, and \(store.name) takes up to \(maximumBytes >> 20) MB")
        }
        return problems
    }
}

/// What a store's rules read of an image file, without decoding its pixels.
public struct ImageFacts: Equatable, Sendable {
    public enum Format: Sendable {
        case png, jpeg, other
    }

    public let size: CGSize
    public let hasAlpha: Bool
    public let format: Format
    public let bytes: Int

    public init(size: CGSize, hasAlpha: Bool, format: Format, bytes: Int) {
        self.size = size
        self.hasAlpha = hasAlpha
        self.format = format
        self.bytes = bytes
    }

    /// The facts of the image in `data`, or nil when it is not one.
    public init?(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let type = CGImageSourceGetType(source).map { $0 as String }
        format = switch type {
        case UTType.png.identifier: .png
        case UTType.jpeg.identifier: .jpeg
        default: .other
        }
        size = CGSize(width: width, height: height)
        hasAlpha = properties[kCGImagePropertyHasAlpha] as? Bool ?? false
        bytes = data.count
    }
}
