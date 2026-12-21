import Foundation

/// A file in a multipart upload.
public struct Media: Sendable, Equatable {
    /// The form field name.
    public let key: String
    /// The file name the server sees.
    public let fileName: String
    /// The file's bytes.
    public let data: Data
    /// The file's MIME type, such as `image/jpeg`.
    public let mimeType: String

    /// A file to upload.
    public init(key: String, fileName: String, data: Data, mimeType: String) {
        self.key = key
        self.fileName = fileName
        self.data = data
        self.mimeType = mimeType
    }
}

/// A `multipart/form-data` body: text fields, then files.
public struct MultipartFormData: Sendable, Equatable {
    /// The boundary between parts.
    public let boundary: String
    /// Text fields, in order.
    public var fields: [(name: String, value: String)]
    /// Files, in order.
    public var media: [Media]

    /// A form; the boundary is random unless given.
    public init(fields: [(name: String, value: String)] = [], media: [Media] = [], boundary: String = "Boundary-\(UUID().uuidString)") {
        self.fields = fields
        self.media = media
        self.boundary = boundary
    }

    /// The `Content-Type` header value, boundary included.
    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    /// The encoded body.
    public func encoded() -> Data {
        let lineBreak = "\r\n"
        var body = Data()
        for field in fields {
            body.append(Data("--\(boundary)\(lineBreak)".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(field.name)\"\(lineBreak)\(lineBreak)".utf8))
            body.append(Data("\(field.value)\(lineBreak)".utf8))
        }
        for file in media {
            body.append(Data("--\(boundary)\(lineBreak)".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(file.key)\"; filename=\"\(file.fileName)\"\(lineBreak)".utf8))
            body.append(Data("Content-Type: \(file.mimeType)\(lineBreak)\(lineBreak)".utf8))
            body.append(file.data)
            body.append(Data(lineBreak.utf8))
        }
        body.append(Data("--\(boundary)--\(lineBreak)".utf8))
        return body
    }

    public static func == (lhs: MultipartFormData, rhs: MultipartFormData) -> Bool {
        lhs.encoded() == rhs.encoded()
    }
}
