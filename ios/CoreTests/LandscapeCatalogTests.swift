import Foundation
import XCTest

final class LandscapeCatalogTests: XCTestCase {
    private struct Work: Decodable {
        let rawValue, title, work, artist, category, license, sha256: String
        let aspect, crop: Double
        let objectURL, imageURL: URL
    }

    func testBundledCollectionAndSourceRecords() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Deep/Landscapes", isDirectory: true)
        let data = try Data(contentsOf: root.appendingPathComponent("Catalog.json"))
        let works = try JSONDecoder().decode([Work].self, from: data)
        let montana = works.filter { $0.category == "Montana" }
        let historic = works.filter { $0.category == "Historic Montana" }
        XCTAssertGreaterThanOrEqual(historic.count, 24)
        XCTAssertGreaterThanOrEqual(montana.count, 20)
        XCTAssertGreaterThanOrEqual(works.count - montana.count - historic.count, 110)
        XCTAssertEqual(Set(works.map { $0.rawValue.lowercased() }).count, works.count)
        XCTAssertEqual(Set(works.map(\.objectURL)).count, works.count)
        XCTAssertEqual(Set(works.map(\.sha256)).count, works.count)

        let files = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".jpg") }
        XCTAssertEqual(Set(files), Set(works.map { $0.rawValue + ".jpg" }))
        for item in works {
            XCTAssertTrue((0...1).contains(item.crop) && item.aspect > 0, item.title)
            XCTAssertEqual(item.license, "CC0-1.0", item.title)
            XCTAssertEqual(item.objectURL.scheme, "https")
            XCTAssertEqual(item.imageURL.scheme, "https")
            XCTAssertFalse(item.artist.isEmpty || item.title.isEmpty || item.work.isEmpty || item.category.isEmpty)
            let image = try Data(contentsOf: root.appendingPathComponent(item.rawValue + ".jpg"), options: .mappedIfSafe)
            XCTAssertEqual(Array(image.prefix(2)), [0xff, 0xd8], item.title)
            XCTAssertEqual(Array(image.suffix(2)), [0xff, 0xd9], item.title)
        }
    }
}
