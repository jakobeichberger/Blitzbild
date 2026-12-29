import XCTest
@testable import Blitzbild

@MainActor
final class HelpTests: XCTestCase {
    private let topics = HelpTopic.all(shortcut: "⌃F5", repeatShortcut: nil)

    func testShowsChosenShortcut() {
        XCTAssertEqual(topics[0].entries[0].keys, "⌃F5")
        XCTAssertTrue(topics[0].entries[0].text.contains("⌃F5"))
        let without = HelpTopic.all(shortcut: nil, repeatShortcut: nil)[0].entries[0]
        XCTAssertEqual(without.keys, "")
        XCTAssertTrue(without.text.contains("Tastenkürzel"))
    }

    func testExplainsEveryTool() throws {
        let titles = try XCTUnwrap(topics.first { $0.id == "draw" }).entries.map(\.title)
        for tool in Tool.allCases { XCTAssertTrue(titles.contains(tool.title), tool.title) }
    }

    func testSearch() {
        XCTAssertEqual(HelpTopic.search("  ", in: topics).count, topics.count)
        XCTAssertEqual(HelpTopic.search("kennworter", in: topics).flatMap(\.entries).map(\.title), ["Verpixeln"])
        XCTAssertEqual(HelpTopic.search("gif kürzen", in: topics).map(\.id), ["video"])
        XCTAssertEqual(HelpTopic.search("markieren", in: topics).first?.entries.count, topics.first { $0.id == "draw" }?.entries.count)
        XCTAssertTrue(HelpTopic.search("xyzxyz", in: topics).isEmpty)
    }

    func testSymbolsExist() {
        for symbol in topics.map(\.symbol) + topics.flatMap(\.entries).compactMap(\.symbol) {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), symbol)
        }
    }
}
