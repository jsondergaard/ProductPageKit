import Foundation
import HTTPTypes
import ProductPageKitHTTP

/// One file put in Azure Blob Storage at an address that carries its own
/// permission, in blocks: a single request takes few megabytes under the
/// older versions of the service an address may name.
struct BlobUpload {
    let url: URL
    let transport: any StoreTransport
    let retry: Retry

    static let blockSize = 4 << 20

    func put(_ data: Data) async throws {
        var blocks: [String] = []
        var start = data.startIndex
        while start < data.endIndex {
            let end = min(start + Self.blockSize, data.endIndex)
            // Base 64, and all of one length, as the service asks.
            let id = Data(String(format: "%08d", blocks.count).utf8).base64EncodedString()
            try await send("comp=block&blockid=\(id.replacingOccurrences(of: "=", with: "%3D"))", data[start..<end],
                           contentType: "application/octet-stream")
            blocks.append(id)
            start = end
        }
        let list = "<?xml version=\"1.0\" encoding=\"utf-8\"?><BlockList>" + blocks.map { "<Latest>\($0)</Latest>" }.joined() + "</BlockList>"
        try await send("comp=blocklist", Data(list.utf8), contentType: "application/xml")
    }

    private func send(_ query: String, _ body: Data, contentType: String) async throws {
        let path = url.path(percentEncoded: true)
        let permission = url.query(percentEncoded: true).map { "\($0)&" } ?? ""
        var request = HTTPRequest(method: .put, scheme: url.scheme, authority: url.host(), path: "\(path)?\(permission)\(query)")
        request.headerFields[.contentType] = contentType
        let (response, answer) = try await retry.send(.put) { try await transport.send(request, body: body) }
        guard response.status.code < 400 else {
            // Without the query, which lets whoever has it upload.
            throw StoreAPIError(status: response.status.code, method: "PUT", path: path, message: String(decoding: answer, as: UTF8.self))
        }
    }
}
