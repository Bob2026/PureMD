import Foundation
import UniformTypeIdentifiers

public enum DocumentLoadError: Error, LocalizedError, Equatable {
    case unreadableFile(String)
    case isDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            return "Unable to read file: \(name)"
        case .isDirectory(let name):
            return "Cannot open folder: \(name)"
        }
    }
}

public struct LoadedDocument: Sendable, Equatable {
    public let url: URL
    public let title: String
    public let markdown: String

    public init(url: URL, title: String, markdown: String) {
        self.url = url
        self.title = title
        self.markdown = markdown
    }
}

public enum DocumentLoader {
    public static let supportedExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext"
    ]

    public static func isMarkdownFile(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func load(from url: URL) throws -> LoadedDocument {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir) else {
            throw DocumentLoadError.unreadableFile(standardized.lastPathComponent)
        }
        if isDir.boolValue {
            throw DocumentLoadError.isDirectory(standardized.lastPathComponent)
        }

        let data: Data
        do {
            data = try Data(contentsOf: standardized)
        } catch {
            throw DocumentLoadError.unreadableFile(standardized.lastPathComponent)
        }

        let text = decodeText(from: data)
        return LoadedDocument(
            url: standardized,
            title: standardized.lastPathComponent,
            markdown: text
        )
    }

    public static func decodeText(from data: Data) -> String {
        if data.isEmpty {
            return ""
        }

        // Handle UTF-8 BOM
        if data.starts(with: [0xEF, 0xBB, 0xBF]),
           let str = String(data: data.dropFirst(3), encoding: .utf8) {
            return str
        }

        // Handle UTF-16 BOM (LE / BE)
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let str = String(data: data, encoding: .utf16) {
            return str
        }

        // Standard UTF-8 when clean (no unexpected C0 control/NUL bytes)
        if let utf8 = String(data: data, encoding: .utf8),
           !containsUnexpectedControlCharacters(utf8) {
            return utf8
        }

        // Fast-path strong NUL-byte cadence for BOM-less UTF-16LE / UTF-16BE
        if let utf16ByNuls = detectUTF16ByNulCadence(in: data) {
            return utf16ByNuls
        }

        // Score candidate legacy / BOM-less encodings (UTF-16LE, UTF-16BE, GB18030)
        var candidates: [(String, Int)] = []

        if data.count >= 2 && data.count % 2 == 0 {
            if let le = String(data: data, encoding: .utf16LittleEndian) {
                candidates.append((le, textPlausibilityScore(le)))
            }
            if let be = String(data: data, encoding: .utf16BigEndian) {
                candidates.append((be, textPlausibilityScore(be)))
            }
        }

        let gb18030CF = CFStringEncodings.GB_18030_2000.rawValue
        let gb18030NS = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(gb18030CF))
        let gb18030 = String.Encoding(rawValue: gb18030NS)
        if let gb = String(data: data, encoding: gb18030),
           !containsUnexpectedControlCharacters(gb) {
            candidates.append((gb, textPlausibilityScore(gb)))
        }

        if let best = candidates.max(by: { $0.1 < $1.1 }), best.1 > 0 {
            return best.0
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func detectUTF16ByNulCadence(in data: Data) -> String? {
        guard data.count >= 4, data.count % 2 == 0 else { return nil }
        let sampleLimit = min(data.count, 4096)
        var evenNuls = 0
        var oddNuls = 0
        var idx = 0
        while idx < sampleLimit {
            if data[idx] == 0 { evenNuls += 1 }
            if data[idx + 1] == 0 { oddNuls += 1 }
            idx += 2
        }
        if oddNuls >= 2 && oddNuls > evenNuls * 2,
           let str = String(data: data, encoding: .utf16LittleEndian),
           !containsUnexpectedControlCharacters(str) {
            return str
        }
        if evenNuls >= 2 && evenNuls > oddNuls * 2,
           let str = String(data: data, encoding: .utf16BigEndian),
           !containsUnexpectedControlCharacters(str) {
            return str
        }
        return nil
    }

    private static func containsUnexpectedControlCharacters(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0C && v != 0x0D {
                return true
            }
        }
        return false
    }

    private static func textPlausibilityScore(_ text: String) -> Int {
        var score = 0
        var checked = 0
        for scalar in text.unicodeScalars {
            if checked >= 2048 { break }
            checked += 1
            let v = scalar.value
            switch v {
            case 0x09, 0x0A, 0x0C, 0x0D, 0x20...0x7E:
                score += 3
            case 0x4E00...0x9FFF:
                score += 3
            case 0x3000...0x303F, 0xFF00...0xFFEF, 0x2000...0x206F:
                score += 3
            case 0x00A0...0x024F, 0x3040...0x30FF:
                score += 2
            case 0x0000...0x001F, 0x007F...0x009F:
                score -= 12
            case 0xE000...0xF8FF, 0xFFFD, 0xFFFE, 0xFFFF:
                score -= 15
            default:
                score -= 2
            }
        }
        return score
    }
}

public enum AssetURLMapper {
    public static let scheme = "puremd-asset"
    public static let host = "local"

    public static func baseURL(forDocumentFile fileURL: URL) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = fileURL.standardizedFileURL.path
        return components.url
    }

    public static func fileURL(fromAssetURL assetURL: URL) -> URL? {
        guard assetURL.scheme?.lowercased() == scheme,
              assetURL.host?.lowercased() == host else {
            return nil
        }
        let path = assetURL.path
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path).standardizedFileURL
    }

    /// Verifies that an asset file is an image and resides within an allowed local scope
    /// relative to the opened Markdown document (document directory or up to 2 ancestor levels).
    public static func isAllowedLocalImage(_ assetFileURL: URL, relativeToDocument documentURL: URL) -> Bool {
        let resolvedAsset = assetFileURL.resolvingSymlinksInPath().standardizedFileURL
        let resolvedDocDir = documentURL.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL

        guard isSupportedImageFile(resolvedAsset) else {
            return false
        }

        var allowedRoot = resolvedDocDir
        for _ in 0..<2 {
            let parent = allowedRoot.deletingLastPathComponent()
            if parent.path == "/" || parent.path == allowedRoot.path {
                break
            }
            allowedRoot = parent
        }

        let rootPrefix = allowedRoot.path.hasSuffix("/") ? allowedRoot.path : allowedRoot.path + "/"
        return resolvedAsset.path.hasPrefix(rootPrefix)
    }

    public static func isSupportedImageFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return false }
        let explicitImageExts: Set<String> = [
            "png", "jpg", "jpeg", "gif", "svg", "webp", "avif", "bmp", "tif", "tiff", "heic", "heif", "ico"
        ]
        if explicitImageExts.contains(ext) {
            return true
        }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .image) {
            return true
        }
        return false
    }

    public static func mimeType(forFileURL url: URL) -> String {
        if let type = UTType(filenameExtension: url.pathExtension),
           let mime = type.preferredMIMEType {
            return mime
        }
        switch url.pathExtension.lowercased() {
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "avif": return "image/avif"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "ico": return "image/x-icon"
        default: return "application/octet-stream"
        }
    }
}
