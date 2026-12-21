import AVFoundation
import XCTest
@testable import CountingMyself

@MainActor
final class ClipPlayerTests: XCTestCase {
    private func makeLongTone() throws -> (directory: URL, url: URL) {
        let directory = try TestAudio.makeTempDirectory(prefix: "clip-player")
        let url = directory.appendingPathComponent("take.wav")
        try TestAudio.writeTone(to: url, seconds: 0.6, amplitude: 0.4, frequency: 330)
        return (directory, url)
    }

    func testPreviewPlaysTrimmedClipAndFinishesCleanly() async throws {
        let fixture = try makeLongTone()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let player = ClipPlayer()
        player.play(url: fixture.url)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.playingURL, fixture.url)

        let deadline = Date().addingTimeInterval(4)
        while player.isPlaying, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertFalse(player.isPlaying, "Preview should finish on its own")
        XCTAssertNil(player.playingURL)
    }

    func testPreviewTogglesOffWhilePlaying() throws {
        let fixture = try makeLongTone()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let player = ClipPlayer()
        player.play(url: fixture.url)
        XCTAssertTrue(player.isPlaying)

        player.toggle(url: fixture.url)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.playingURL)

        // Starting again after stopping works.
        player.play(url: fixture.url)
        XCTAssertTrue(player.isPlaying)
        player.stop()
    }

    func testPreviewIgnoresUnreadableFile() throws {
        let directory = try TestAudio.makeTempDirectory(prefix: "clip-player")
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = directory.appendingPathComponent("missing.m4a")

        let player = ClipPlayer()
        player.play(url: missing)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.playingURL)
    }
}
