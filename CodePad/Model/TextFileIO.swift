import Foundation

/// Line ending style detected on load and restored on save.
nonisolated enum LineEnding: String, CaseIterable, Sendable {
    case lf = "LF"
    case crlf = "CRLF"

    var sequence: String { self == .lf ? "\n" : "\r\n" }
}

/// Text encodings CodePad can read and write.
nonisolated enum TextEncoding: String, CaseIterable, Sendable {
    case utf8 = "UTF-8"
    case utf8BOM = "UTF-8 with BOM"
    case utf16LE = "UTF-16 LE"
    case utf16BE = "UTF-16 BE"
    case latin1 = "ISO 8859-1"

    var stringEncoding: String.Encoding {
        switch self {
        case .utf8, .utf8BOM: .utf8
        case .utf16LE: .utf16LittleEndian
        case .utf16BE: .utf16BigEndian
        case .latin1: .isoLatin1
        }
    }
}

nonisolated struct DecodedText: Sendable, Equatable {
    var text: String
    var encoding: TextEncoding
    var lineEnding: LineEnding
}

nonisolated enum TextFileError: LocalizedError {
    case binary(String)
    case undecodable(String)
    case unencodable(String)

    var errorDescription: String? {
        switch self {
        case .binary(let name): "“\(name)” appears to be a binary file and can't be opened in the text editor."
        case .undecodable(let name): "“\(name)” uses an unsupported text encoding."
        case .unencodable(let name): "“\(name)” contains characters that can't be saved in its current encoding."
        }
    }
}

/// Reading and writing text files with coordination, security scoping, encoding and EOL handling.
nonisolated enum TextFileIO {
    static func decode(_ data: Data, fileName: String = "file") throws -> DecodedText {
        let bytes = [UInt8](data.prefix(4))
        var text: String?
        var encoding: TextEncoding = .utf8

        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            text = String(data: data.dropFirst(3), encoding: .utf8)
            encoding = .utf8BOM
        } else if bytes.starts(with: [0xFF, 0xFE]) {
            text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
            encoding = .utf16LE
        } else if bytes.starts(with: [0xFE, 0xFF]) {
            text = String(data: data.dropFirst(2), encoding: .utf16BigEndian)
            encoding = .utf16BE
        } else {
            if data.prefix(8192).contains(0) {
                throw TextFileError.binary(fileName)
            }
            if let utf8 = String(data: data, encoding: .utf8) {
                text = utf8
                encoding = .utf8
            } else if let latin1 = String(data: data, encoding: .isoLatin1) {
                text = latin1
                encoding = .latin1
            }
        }

        guard var result = text else { throw TextFileError.undecodable(fileName) }
        let lineEnding: LineEnding = result.contains("\r\n") ? .crlf : .lf
        if lineEnding == .crlf {
            result = result.replacingOccurrences(of: "\r\n", with: "\n")
        }
        return DecodedText(text: result, encoding: encoding, lineEnding: lineEnding)
    }

    static func encode(_ text: String, encoding: TextEncoding, lineEnding: LineEnding, fileName: String = "file") throws -> Data {
        let output = lineEnding == .crlf ? text.replacingOccurrences(of: "\n", with: "\r\n") : text
        guard let body = output.data(using: encoding.stringEncoding) else {
            throw TextFileError.unencodable(fileName)
        }
        switch encoding {
        case .utf8BOM: return Data([0xEF, 0xBB, 0xBF]) + body
        case .utf16LE: return Data([0xFF, 0xFE]) + body
        case .utf16BE: return Data([0xFE, 0xFF]) + body
        case .utf8, .latin1: return body
        }
    }

    static func read(_ url: URL) throws -> DecodedText {
        let data = try coordinatedRead(url)
        return try decode(data, fileName: url.lastPathComponent)
    }

    static func write(_ text: String, to url: URL, encoding: TextEncoding, lineEnding: LineEnding) throws {
        let data = try encode(text, encoding: encoding, lineEnding: lineEnding, fileName: url.lastPathComponent)
        try coordinatedWrite(data, to: url)
    }

    static func coordinatedRead(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var coordinatorError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinatorError { throw coordinatorError }
        return try result.get()
    }

    static func coordinatedWrite(_ data: Data, to url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var coordinatorError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { writeURL in
            do { try data.write(to: writeURL, options: .atomic) } catch { writeError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let writeError { throw writeError }
    }
}
