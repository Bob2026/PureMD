import Foundation
import cmark_gfm
import cmark_gfm_extensions

public enum MarkdownRenderer {
    private static let extensionNames = [
        "table",
        "strikethrough",
        "autolink",
        "tasklist",
        "tagfilter"
    ]

    private static let ensureRegistered: Void = {
        cmark_gfm_core_extensions_ensure_registered()
    }()

    /// Renders a Markdown string into a complete, self-contained HTML document.
    public static func renderDocument(markdown: String, title: String) -> String {
        let cleaned = stripYAMLFrontmatter(from: markdown)
        let rawBody = renderHTMLBody(from: cleaned)
        let withHeadingIDs = addHeadingIDs(to: rawBody)
        let withWrappedTables = wrapTables(in: withHeadingIDs)
        let safeBody = sanitizeDangerousAttributes(in: withWrappedTables)
        let escapedTitle = escapeHTML(title)

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(AssetURLMapper.scheme): data: https: http:; style-src 'unsafe-inline'; font-src 'self' data:;">
        <title>\(escapedTitle)</title>
        <style>
        \(documentCSS)
        </style>
        </head>
        <body>
        <main class="markdown-body">
        \(safeBody)
        </main>
        </body>
        </html>
        """
    }

    /// Minimal empty-state screen shown only when launching the app without a file.
    public static func renderEmptyState() -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline';">
        <title>PureMD</title>
        <style>
        \(documentCSS)
        html, body {
            height: 100%;
            margin: 0;
        }
        .empty-state {
            height: 100%;
            display: flex;
            flex-direction: column;
            align-items: center;
            justify-content: center;
            text-decoration: none;
            color: var(--muted);
            user-select: none;
            -webkit-user-select: none;
            padding: 32px;
            box-sizing: border-box;
        }
        .empty-mark {
            font-size: 28px;
            font-weight: 600;
            letter-spacing: 0.06em;
            color: var(--fg);
            opacity: 0.22;
            margin-bottom: 14px;
        }
        .empty-hint {
            font-size: 14px;
            color: var(--muted);
            letter-spacing: 0.01em;
        }
        .empty-state:hover .empty-hint {
            color: var(--fg);
        }
        </style>
        </head>
        <body>
        <a class="empty-state" href="puremd-action://open">
            <div class="empty-mark">PureMD</div>
            <div class="empty-hint">Drop a Markdown file here, or press ⌘O to open</div>
        </a>
        </body>
        </html>
        """
    }

    /// Converts Markdown text into HTML fragment using cmark-gfm.
    public static func renderHTMLBody(from markdown: String) -> String {
        _ = ensureRegistered

        let options = Int32(
            CMARK_OPT_UNSAFE |
            CMARK_OPT_FOOTNOTES |
            CMARK_OPT_TABLE_PREFER_STYLE_ATTRIBUTES
        )

        guard let parser = cmark_parser_new(options) else {
            return "<p>\(escapeHTML(markdown))</p>"
        }
        defer { cmark_parser_free(parser) }

        for extName in extensionNames {
            extName.withCString { cName in
                if let ext = cmark_find_syntax_extension(cName) {
                    cmark_parser_attach_syntax_extension(parser, ext)
                }
            }
        }

        let utf8Bytes = Array(markdown.utf8)
        utf8Bytes.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                base.withMemoryRebound(to: CChar.self, capacity: buffer.count) { cChars in
                    cmark_parser_feed(parser, cChars, buffer.count)
                }
            }
        }

        guard let doc = cmark_parser_finish(parser) else {
            return ""
        }
        defer { cmark_node_free(doc) }

        let extensions = cmark_parser_get_syntax_extensions(parser)
        guard let htmlPtr = cmark_render_html(doc, options, extensions) else {
            return ""
        }
        defer { free(htmlPtr) }

        return String(cString: htmlPtr)
    }

    /// Strips valid YAML frontmatter block (`---\nkey: value\n---`) at the very start of a document.
    public static func stripYAMLFrontmatter(from markdown: String) -> String {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count >= 3,
              lines[0].trimmingCharacters(in: .whitespaces) == "---" else {
            return markdown
        }

        var closingIndex: Int?
        for i in 1..<lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                closingIndex = i
                break
            }
        }

        guard let endIdx = closingIndex, endIdx > 1 else {
            return markdown
        }

        var hasKeyValue = false
        for i in 1..<endIdx {
            let rawLine = String(lines[i])
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }
            if rawLine.hasPrefix(" ") || rawLine.hasPrefix("\t") || trimmed.hasPrefix("- ") {
                continue
            }
            if isYAMLKeyValueLine(trimmed) {
                hasKeyValue = true
                continue
            }
            return markdown
        }

        guard hasKeyValue else {
            return markdown
        }

        return lines[(endIdx + 1)...].joined(separator: "\n")
    }

    private static func isYAMLKeyValueLine(_ trimmedLine: String) -> Bool {
        guard let colonIdx = trimmedLine.firstIndex(of: ":") else {
            return false
        }
        let key = trimmedLine[..<colonIdx]
        guard !key.isEmpty else { return false }

        let validKey = key.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-"
        }
        guard validKey else { return false }

        let afterColon = trimmedLine.index(after: colonIdx)
        if afterColon == trimmedLine.endIndex {
            return true
        }
        let nextChar = trimmedLine[afterColon]
        return nextChar == " " || nextChar == "\t"
    }

    /// Adds GitHub-style anchor `id` attributes to headings `<h1>`..`<h6>` (preserving existing IDs).
    public static func addHeadingIDs(to html: String) -> String {
        let pattern = #"<h([1-6])>([\s\S]*?)</h\1>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return html
        }

        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return html }

        var usedCounts: [String: Int] = [:]
        var result = ""
        var lastLocation = 0

        for match in matches {
            let fullRange = match.range(at: 0)
            let levelRange = match.range(at: 1)
            let contentRange = match.range(at: 2)

            result += nsHTML.substring(with: NSRange(location: lastLocation, length: fullRange.location - lastLocation))

            let level = nsHTML.substring(with: levelRange)
            let innerHTML = nsHTML.substring(with: contentRange)
            let plainText = stripHTMLTags(from: innerHTML)
            let baseSlug = slugifyHeading(plainText)

            let finalSlug: String
            if let count = usedCounts[baseSlug] {
                usedCounts[baseSlug] = count + 1
                finalSlug = "\(baseSlug)-\(count)"
            } else {
                usedCounts[baseSlug] = 1
                finalSlug = baseSlug
            }

            if finalSlug.isEmpty {
                result += nsHTML.substring(with: fullRange)
            } else {
                result += "<h\(level) id=\"\(escapeHTML(finalSlug))\">\(innerHTML)</h\(level)>"
            }

            lastLocation = fullRange.location + fullRange.length
        }

        result += nsHTML.substring(from: lastLocation)
        return result
    }

    public static func slugifyHeading(_ text: String) -> String {
        let decoded = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        var scalars: [UnicodeScalar] = []
        var lastWasHyphen = false
        for scalar in decoded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" {
                scalars.append(scalar)
                lastWasHyphen = false
            } else if scalar == "-" || CharacterSet.whitespaces.contains(scalar) {
                if !scalars.isEmpty && !lastWasHyphen {
                    scalars.append("-")
                    lastWasHyphen = true
                }
            }
        }
        while scalars.last == "-" {
            scalars.removeLast()
        }
        return String(String.UnicodeScalarView(scalars))
    }

    /// Wraps `<table>` (including tables with HTML attributes) in a horizontally scrollable container.
    public static func wrapTables(in html: String) -> String {
        var output = html
        if let openTableRegex = try? NSRegularExpression(
            pattern: #"<table(?:\s[^>]*)?>"#,
            options: [.caseInsensitive]
        ) {
            output = openTableRegex.stringByReplacingMatches(
                in: output,
                range: NSRange(output.startIndex..., in: output),
                withTemplate: "<div class=\"table-wrap\">$0"
            )
        }
        if let closeTableRegex = try? NSRegularExpression(
            pattern: #"</table>"#,
            options: [.caseInsensitive]
        ) {
            output = closeTableRegex.stringByReplacingMatches(
                in: output,
                range: NSRange(output.startIndex..., in: output),
                withTemplate: "$0</div>"
            )
        }
        return output
    }

    /// Defense-in-depth HTML sanitization scoped strictly to actual HTML open tags (`<tag ...>`),
    /// preserving body prose and escaped code blocks.
    public static func sanitizeDangerousAttributes(in html: String) -> String {
        guard let tagRegex = try? NSRegularExpression(
            pattern: #"<([a-zA-Z][a-zA-Z0-9-]*)(\s+(?:"[^"]*"|'[^']*'|[^>"'])*)?>"#,
            options: []
        ),
        let eventAttrRegex = try? NSRegularExpression(
            pattern: #"\s+on[a-zA-Z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#,
            options: [.caseInsensitive]
        ),
        let dangerousURLRegex = try? NSRegularExpression(
            pattern: #"(href|src|action|formaction)\s*=\s*(["'])\s*(?:javascript:|vbscript:|data:(?!image/))[^"']*\2"#,
            options: [.caseInsensitive]
        ) else {
            return html
        }

        let nsHTML = html as NSString
        let matches = tagRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return html }

        var result = ""
        var lastLocation = 0

        for match in matches {
            let fullRange = match.range(at: 0)
            let attrsRange = match.range(at: 2)

            result += nsHTML.substring(with: NSRange(location: lastLocation, length: fullRange.location - lastLocation))

            if attrsRange.location == NSNotFound || attrsRange.length == 0 {
                result += nsHTML.substring(with: fullRange)
            } else {
                let tagName = nsHTML.substring(with: match.range(at: 1))
                var attrs = nsHTML.substring(with: attrsRange)
                attrs = eventAttrRegex.stringByReplacingMatches(
                    in: attrs,
                    range: NSRange(attrs.startIndex..., in: attrs),
                    withTemplate: ""
                )
                attrs = dangerousURLRegex.stringByReplacingMatches(
                    in: attrs,
                    range: NSRange(attrs.startIndex..., in: attrs),
                    withTemplate: "$1=$2#$2"
                )
                result += "<\(tagName)\(attrs)>"
            }

            lastLocation = fullRange.location + fullRange.length
        }

        result += nsHTML.substring(from: lastLocation)
        return result
    }

    private static func stripHTMLTags(from html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: []) else {
            return html
        }
        return regex.stringByReplacingMatches(
            in: html,
            range: NSRange(html.startIndex..., in: html),
            withTemplate: ""
        )
    }

    public static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let documentCSS = """
    :root {
        color-scheme: light dark;
        --bg: #ffffff;
        --fg: #1d1d1f;
        --muted: #6e6e73;
        --border: #e5e5ea;
        --surface: #f5f5f7;
        --code-bg: #f4f4f6;
        --quote-border: #d2d2d7;
        --link: #0066cc;
        --table-stripe: #fafafa;
    }

    @media (prefers-color-scheme: dark) {
        :root {
            --bg: #161618;
            --fg: #e8e8ed;
            --muted: #98989d;
            --border: #2c2c2e;
            --surface: #1f1f22;
            --code-bg: #222226;
            --quote-border: #48484a;
            --link: #58a6ff;
            --table-stripe: #1b1b1e;
        }
    }

    html {
        background: var(--bg);
        color: var(--fg);
        scroll-behavior: smooth;
        -webkit-font-smoothing: antialiased;
    }

    body {
        margin: 0;
        background: var(--bg);
        color: var(--fg);
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", "PingFang SC", "Hiragino Sans GB", sans-serif;
        font-size: 16px;
        line-height: 1.75;
        word-wrap: break-word;
        overflow-wrap: break-word;
    }

    .markdown-body {
        max-width: 760px;
        margin: 0 auto;
        padding: 36px 44px 72px;
        box-sizing: border-box;
    }

    .markdown-body > *:first-child {
        margin-top: 0;
    }

    .markdown-body > *:last-child {
        margin-bottom: 0;
    }

    h1, h2, h3, h4, h5, h6 {
        margin-top: 1.6em;
        margin-bottom: 0.6em;
        font-weight: 600;
        line-height: 1.3;
        letter-spacing: -0.01em;
    }

    h1 {
        font-size: 1.9em;
        padding-bottom: 0.3em;
        border-bottom: 1px solid var(--border);
    }

    h2 {
        font-size: 1.45em;
        padding-bottom: 0.25em;
        border-bottom: 1px solid var(--border);
    }

    h3 { font-size: 1.2em; }
    h4 { font-size: 1.05em; }
    h5 { font-size: 0.95em; }
    h6 { font-size: 0.9em; color: var(--muted); }

    p {
        margin: 0 0 1em;
    }

    a {
        color: var(--link);
        text-decoration: none;
    }

    a:hover {
        text-decoration: underline;
    }

    strong {
        font-weight: 600;
    }

    ul, ol {
        margin: 0 0 1em;
        padding-left: 1.6em;
    }

    li {
        margin: 0.25em 0;
    }

    li > p {
        margin-bottom: 0.4em;
    }

    li > ul, li > ol {
        margin-top: 0.25em;
        margin-bottom: 0.25em;
    }

    input[type="checkbox"] {
        margin-right: 0.45em;
        vertical-align: middle;
        accent-color: var(--link);
    }

    blockquote {
        margin: 1.1em 0;
        padding: 0.2em 0 0.2em 1em;
        border-left: 3px solid var(--quote-border);
        color: var(--muted);
    }

    blockquote > :last-child {
        margin-bottom: 0;
    }

    code {
        font-family: "SF Mono", ui-monospace, Menlo, Monaco, Consolas, monospace;
        font-size: 0.875em;
        background: var(--code-bg);
        padding: 0.16em 0.38em;
        border-radius: 5px;
    }

    pre {
        margin: 1.1em 0;
        padding: 14px 18px;
        background: var(--code-bg);
        border-radius: 8px;
        overflow-x: auto;
        line-height: 1.55;
    }

    pre code {
        background: transparent;
        padding: 0;
        border-radius: 0;
        font-size: 0.86em;
    }

    hr {
        border: 0;
        border-top: 1px solid var(--border);
        margin: 1.8em 0;
    }

    img {
        max-width: 100%;
        height: auto;
        border-radius: 6px;
        display: inline-block;
    }

    .table-wrap {
        width: 100%;
        overflow-x: auto;
        margin: 1.1em 0;
    }

    table {
        width: 100%;
        border-collapse: collapse;
        font-size: 0.94em;
    }

    th, td {
        padding: 8px 12px;
        border: 1px solid var(--border);
        text-align: left;
    }

    th {
        background: var(--surface);
        font-weight: 600;
    }

    tbody tr:nth-child(even) {
        background: var(--table-stripe);
    }

    del {
        color: var(--muted);
    }

    details {
        margin: 1em 0;
        padding: 8px 14px;
        background: var(--surface);
        border-radius: 8px;
    }

    summary {
        cursor: pointer;
        font-weight: 500;
    }

    .footnotes {
        margin-top: 2.4em;
        padding-top: 1em;
        border-top: 1px solid var(--border);
        font-size: 0.9em;
        color: var(--muted);
    }

    @media (max-width: 600px) {
        .markdown-body {
            padding: 24px 20px 56px;
        }
    }
    """
}
