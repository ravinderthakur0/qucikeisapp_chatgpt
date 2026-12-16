import Foundation
import XCTest
@testable import Quickies

final class QuickiesTests: XCTestCase {
    func testBriefingDurationComesFromBoundedFeedMetadata() {
        XCTAssertEqual(audioDurationSeconds("4:05"), 245)
        XCTAssertEqual(audioDurationSeconds(" 300 "), 300)
        XCTAssertNil(audioDurationSeconds("1:60"))
        XCTAssertNil(audioDurationSeconds("999999999999999999999999"))
    }

    func testSharedStoryRoundTripAndPublisherProtection() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/news?utm_source=reader&edition=local"))
        let story = NewsStory(id: "", title: "Example article", publisher: "Example",
                              summary: "Example summary", url: url, image: nil, category: "Canada", region: "NS", published: nil)
        let share = SharedLinks.share(story)
        let link = try XCTUnwrap(share.split(separator: "\n").dropFirst(2).first.flatMap { URL(string: String($0)) })
        let received = try XCTUnwrap(SharedLinks.open(link))
        XCTAssertEqual(received.title, story.title)
        XCTAssertEqual(received.url.absoluteString, "https://example.com/news?edition=local")
        XCTAssertNil(SharedLinks.open(URL(string: "https://quickies.online/article/bad?url=http://localhost")!))
    }
}
