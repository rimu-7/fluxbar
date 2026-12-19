import AppKit
import Foundation
import Testing
@testable import ClipCore

@Suite(.serialized)
final class PasteboardServiceTests {
    @Test
    @MainActor
    func testExtractsPlainTextAndBrowserImageWithHTMLAndRTFText() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        // 1. Plain text
        pasteboard.clearContents()
        pasteboard.setString("Hello Auvylet", forType: .string)
        let textPayload = PasteboardService.extractPayload(from: pasteboard)
        #expect(textPayload?.content == "Hello Auvylet")
        #expect(textPayload?.formatType == "text")

        // 2. Browser "Copy Image" (PNG + HTML + image URL string, no RTF)
        let image = NSImage(size: NSSize(width: 8, height: 8))
        image.lockFocus()
        NSColor.systemMint.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        image.unlockFocus()
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(rep.representation(using: .png, properties: [:]))

        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        pasteboard.setString("<img src=\"https://example.com/photo.png\">", forType: .html)
        pasteboard.setString("https://example.com/photo.png", forType: .string)
        let browserImagePayload = PasteboardService.extractPayload(from: pasteboard)
        #expect(browserImagePayload?.formatType == "image")
        #expect(browserImagePayload?.imageData == png)

        // 3. TIFF-only image is normalized to PNG
        pasteboard.clearContents()
        pasteboard.setData(tiff, forType: .tiff)
        let tiffPayload = PasteboardService.extractPayload(from: pasteboard)
        #expect(tiffPayload?.formatType == "image")
        #expect(tiffPayload?.imageData?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)

        // 4. Rich text (RTF + string + TIFF) keeps text + RTF
        let rtf = try #require(NSAttributedString(string: "Rich Note").rtf(
            from: NSRange(location: 0, length: 9),
            documentAttributes: [:]
        ))
        pasteboard.clearContents()
        pasteboard.setString("Rich Note", forType: .string)
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setData(tiff, forType: .tiff)
        let rtfPayload = PasteboardService.extractPayload(from: pasteboard)
        #expect(rtfPayload?.formatType == "text")
        #expect(rtfPayload?.content == "Rich Note")
        #expect(rtfPayload?.payload == rtf)
    }

    @Test
    @MainActor
    func testCheckForChangesRecordsClipToDatabase() async throws {
        let db = try DatabaseManager(inMemory: true)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let service = PasteboardService(databaseManager: db, pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("Copied from test", forType: .string)

        service.checkForChanges()
        try await Task.sleep(for: .milliseconds(150))

        let clips = try db.listClips(ClipQuery())
        let firstID = try #require(clips.first?.id)
        let saved = try #require(try db.fetchClip(id: firstID))
        #expect(saved.content == "Copied from test")
    }
}
