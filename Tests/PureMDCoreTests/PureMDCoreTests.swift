import Testing
import Foundation
@testable import PureMDCore

@Suite("PureMDCore Tests")
struct PureMDCoreTests {

    @Test("Basic GFM elements")
    func testBasicGFMElements() {
        let md = """
        # Heading One

        This is **bold**, *italic*, ~~strikethrough~~, and `inline code`.

        - [x] Completed task
        - [ ] Open task

        | Name | Value | Alignment |
        | :--- | :---: | ---: |
        | Alpha | 100 | 3.14 |

        ```swift
        let x = 42
        ```

        > Quoted passage

        Visit https://example.com for more.
        """

        let html = MarkdownRenderer.renderDocument(markdown: md, title: "test.md")

        #expect(html.contains("<h1 id=\"heading-one\">Heading One</h1>"))
        #expect(html.contains("<strong>bold</strong>"))
        #expect(html.contains("<em>italic</em>"))
        #expect(html.contains("<del>strikethrough</del>"))
        #expect(html.contains("<code>inline code</code>"))
        #expect(html.contains("type=\"checkbox\""))
        #expect(html.contains("checked=\"\""))
        #expect(html.contains("<div class=\"table-wrap\"><table>"))
        #expect(html.contains("text-align: center"))
        #expect(html.contains("text-align: right"))
        #expect(html.contains("language-swift"))
        #expect(html.contains("<blockquote>"))
        #expect(html.contains("href=\"https://example.com\""))
    }

    @Test("Heading slugification and deduplication")
    func testHeadingSlugificationAndDeduplication() {
        let md = """
        # Getting Started
        ## 安装 & 配置
        ## Getting Started
        ### `Code` Title!
        """

        let body = MarkdownRenderer.addHeadingIDs(to: MarkdownRenderer.renderHTMLBody(from: md))
        #expect(body.contains("id=\"getting-started\""))
        #expect(body.contains("id=\"安装-配置\""))
        #expect(body.contains("id=\"getting-started-1\""))
        #expect(body.contains("id=\"code-title\""))
    }

    @Test("YAML frontmatter stripped only when valid YAML (not URLs or prose)")
    func testYAMLFrontmatterStrippedOnlyWhenValidYAML() {
        let withYAML = """
        ---
        title: My Note
        date: 2026-12-31
        tags:
          - swift
          - macos
        ---

        # Body Heading
        """

        let stripped = MarkdownRenderer.stripYAMLFrontmatter(from: withYAML)
        #expect(!stripped.contains("title: My Note"))
        #expect(stripped.contains("# Body Heading"))

        let withHorizontalRules = """
        ---
        This is regular prose between horizontal rules, not YAML frontmatter.
        ---

        # Second Section
        """
        #expect(MarkdownRenderer.stripYAMLFrontmatter(from: withHorizontalRules) == withHorizontalRules)

        let withURLBetweenRules = """
        ---
        https://example.com/docs
        ---

        # Third Section
        """
        #expect(MarkdownRenderer.stripYAMLFrontmatter(from: withURLBetweenRules) == withURLBetweenRules)
    }

    @Test("Security sanitization preserves prose and code blocks while blocking XSS")
    func testSecuritySanitization() {
        let doc = """
        Regular text only=true stays intact, and online=1 is preserved.

        ```html
        <button onclick="doSomething()">Click</button>
        <a href="javascript:void(0)">Example</a>
        ```

        <script>alert('xss')</script>
        <iframe src="https://evil.com"></iframe>
        <img src="x" onerror="alert(1)">
        <a href="javascript:alert(2)" onclick="evil()">Click</a>
        <a href="data:text/html,<script>alert(4)</script>">data-html</a>

        [Malicious link](javascript:alert(3))
        """

        let html = MarkdownRenderer.renderDocument(markdown: doc, title: "xss.md")

        #expect(html.contains("Regular text only=true stays intact, and online=1 is preserved."))
        #expect(html.contains("&lt;button onclick=&quot;doSomething()&quot;&gt;Click&lt;/button&gt;"))
        #expect(html.contains("&lt;a href=&quot;javascript:void(0)&quot;&gt;Example&lt;/a&gt;"))

        #expect(html.contains("Content-Security-Policy"))
        #expect(html.contains("default-src 'none'"))
        #expect(!html.contains("<script>"))
        #expect(!html.contains("<iframe"))
        #expect(!html.contains("<img src=\"x\" onerror="))
        #expect(html.contains("<img src=\"x\">"))
        #expect(html.contains("<a href=\"#\">Click</a>"))
        #expect(html.contains("<a href=\"#\">data-html</a>"))
        #expect(html.contains("<a href=\"#\">Malicious link</a>"))
    }

    @Test("Tables with attributes are wrapped with balanced divs")
    func testWrapTablesBalanced() {
        let raw = "<table border=\"1\" class=\"demo\"><tr><td>A</td></tr></table>"
        let wrapped = MarkdownRenderer.wrapTables(in: raw)
        #expect(wrapped == "<div class=\"table-wrap\"><table border=\"1\" class=\"demo\"><tr><td>A</td></tr></table></div>")
    }

    @Test("Empty state HTML")
    func testEmptyStateHTML() {
        let html = MarkdownRenderer.renderEmptyState()
        #expect(html.contains("PureMD"))
        #expect(html.contains("puremd-action://open"))
        #expect(html.contains("⌘O"))
    }

    @Test("DocumentLoader encodings (UTF-8 BOM, BOM-less UTF-16LE/BE, GB18030) and errors")
    func testDocumentLoaderEncodings() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("puremd-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // UTF-8 with BOM
        let bomURL = tempDir.appendingPathComponent("utf8-bom.md")
        var bomData = Data([0xEF, 0xBB, 0xBF])
        bomData.append("# Hello 世界".data(using: .utf8)!)
        try bomData.write(to: bomURL)
        let bomDoc = try DocumentLoader.load(from: bomURL)
        #expect(bomDoc.markdown == "# Hello 世界")
        #expect(bomDoc.title == "utf8-bom.md")

        // BOM-less UTF-16LE / UTF-16BE
        for sample in ["Hello", "# BOM-less UTF-16 Test\n你好世界", "你好世界", "第一章\n"] {
            let leURL = tempDir.appendingPathComponent("utf16le-\(UUID().uuidString).md")
            try sample.data(using: .utf16LittleEndian)!.write(to: leURL)
            #expect(try DocumentLoader.load(from: leURL).markdown == sample)

            let beURL = tempDir.appendingPathComponent("utf16be-\(UUID().uuidString).md")
            try sample.data(using: .utf16BigEndian)!.write(to: beURL)
            #expect(try DocumentLoader.load(from: beURL).markdown == sample)
        }

        // GB18030
        let gbURL = tempDir.appendingPathComponent("gb18030.md")
        let gbCF = CFStringEncodings.GB_18030_2000.rawValue
        let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(gbCF)))
        let gbData = "# 中文编码测试".data(using: gbEncoding)!
        try gbData.write(to: gbURL)
        let gbDoc = try DocumentLoader.load(from: gbURL)
        #expect(gbDoc.markdown == "# 中文编码测试")

        // Empty file
        let emptyURL = tempDir.appendingPathComponent("empty.md")
        try Data().write(to: emptyURL)
        let emptyDoc = try DocumentLoader.load(from: emptyURL)
        #expect(emptyDoc.markdown == "")

        // Directory error
        #expect(throws: DocumentLoadError.isDirectory(tempDir.lastPathComponent)) {
            try DocumentLoader.load(from: tempDir)
        }

        // Missing file error
        let missingURL = tempDir.appendingPathComponent("missing.md")
        #expect(throws: DocumentLoadError.unreadableFile("missing.md")) {
            try DocumentLoader.load(from: missingURL)
        }
    }

    @Test("AssetURLMapper Unicode, special characters, and image scope enforcement")
    func testAssetURLMappingAndSecurityScope() throws {
        let docURL = URL(fileURLWithPath: "/Users/test/workspace/docs/sub/README.md")
        _ = try #require(AssetURLMapper.baseURL(forDocumentFile: docURL))

        let localImg = URL(fileURLWithPath: "/Users/test/workspace/docs/sub/images/diagram 1.png")
        #expect(AssetURLMapper.isAllowedLocalImage(localImg, relativeToDocument: docURL))

        let siblingImg = URL(fileURLWithPath: "/Users/test/workspace/docs/assets/pic.svg")
        #expect(AssetURLMapper.isAllowedLocalImage(siblingImg, relativeToDocument: docURL))

        let nonImage = URL(fileURLWithPath: "/Users/test/workspace/docs/sub/secret.txt")
        #expect(!AssetURLMapper.isAllowedLocalImage(nonImage, relativeToDocument: docURL))

        let outsideImg = URL(fileURLWithPath: "/tmp/unrelated.png")
        #expect(!AssetURLMapper.isAllowedLocalImage(outsideImg, relativeToDocument: docURL))

        let specialDoc = URL(fileURLWithPath: "/Users/test/My Docs/100% Note #1/README.md")
        let specialBase = try #require(AssetURLMapper.baseURL(forDocumentFile: specialDoc))
        let imgAssetURL = try #require(URL(string: "images/图 1.png", relativeTo: specialBase)?.absoluteURL)
        #expect(AssetURLMapper.fileURL(fromAssetURL: imgAssetURL)?.path == "/Users/test/My Docs/100% Note #1/images/图 1.png")

        let anchorURL = try #require(URL(string: "#overview", relativeTo: specialBase)?.absoluteURL)
        #expect(anchorURL.path == specialBase.path)
        #expect(anchorURL.fragment == "overview")

        #expect(AssetURLMapper.mimeType(forFileURL: URL(fileURLWithPath: "/a/b.png")) == "image/png")
        #expect(AssetURLMapper.mimeType(forFileURL: URL(fileURLWithPath: "/a/b.svg")) == "image/svg+xml")
    }
}
