import Foundation
import XCTest

@testable import RorkDeviceCLI

/// What a command leaves behind when it is killed while standard output goes
/// to another program or a file.
final class CommandOutputFlushTests: XCTestCase {
    func testPrintedLineLeavesTheProcessBeforeItEnds() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        defer {
            try? FileManager.default.removeItem(at: url)
        }

        try withStandardOutput(redirectedTo: url) {
            CommandOutput.print("Installing 40%")

            let written = try String(contentsOf: url, encoding: .utf8)
            XCTAssertEqual(
                written.trimmingCharacters(in: .newlines),
                "Installing 40%"
            )
        }
    }

    /// Points the process's standard output at a file while `body` runs.
    private func withStandardOutput(
        redirectedTo url: URL,
        _ body: () throws -> Void
    ) throws {
        #if os(Windows)
        let (dup, dup2, close, fileno) = (_dup, _dup2, _close, _fileno)
        #endif
        fflush(stdout)
        let file = try XCTUnwrap(fopen(url.path, "w"))
        let original = dup(fileno(stdout))
        XCTAssertGreaterThanOrEqual(dup2(fileno(file), fileno(stdout)), 0)
        defer {
            fflush(stdout)
            _ = dup2(original, fileno(stdout))
            _ = close(original)
            fclose(file)
        }
        try body()
    }
}
