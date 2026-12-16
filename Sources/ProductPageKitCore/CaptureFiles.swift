public import Foundation

/// Files the app reads over loopback HTTP while it is captured, such as a
/// film its player plays, served at `http://127.0.0.1:<port>/<name>`. A
/// theme can draw from them too: a still through `FrameSource.file`, a
/// movie through `VideoScreen.movie`.
public protocol CaptureFiles: Sendable {
    /// The port the app expects them on.
    var port: UInt16 { get }
    /// Every file's name.
    var names: [String] { get }
    /// Makes sure each named file is in `directory`, which the cache keeps
    /// between runs, so a file already there need not be made again.
    func prepare(in directory: URL, log: @escaping @Sendable (String) -> Void) async throws
    /// What the app gets for `request` in place of the file its path names,
    /// or nil for that file: a server's API, whose answers a path alone
    /// does not tell apart, or one of the files under another path. Asked
    /// before the files are looked up, for every request; only a GET or
    /// HEAD falls through to the files. Nil unless a project answers.
    func answer(_ request: CaptureFileRequest) -> CaptureFileAnswer?
}

extension CaptureFiles {
    public func answer(_ request: CaptureFileRequest) -> CaptureFileAnswer? { nil }
}

/// A request the app makes of its capture files.
public struct CaptureFileRequest: Sendable, Equatable {
    /// `GET`, `HEAD`, `POST` and the like.
    public let method: String
    /// Decoded, from its leading slash and without the query:
    /// `/player_api.php`.
    public let path: String
    /// The query's items, decoded, in their order.
    public let query: [URLQueryItem]
    /// What a `POST` or `PUT` sends; empty for a `GET`.
    public let body: Data

    public init(method: String = "GET", path: String, query: [URLQueryItem] = [], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
    }

    /// The first value the query gives `name`, or nil when it gives none.
    public subscript(_ name: String) -> String? {
        query.first { $0.name == name }?.value
    }
}

/// What a project answers a `CaptureFileRequest` with.
public enum CaptureFileAnswer: Sendable, Equatable {
    /// These bytes, as `contentType`.
    case data(Data, contentType: String)
    /// The file of this name, served as a request for it is: whole or in
    /// the range asked for. One the files do not name is not found.
    case file(String)
}
