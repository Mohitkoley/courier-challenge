import Foundation
import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testStoreReadsMissingAndPersistsReplacement() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let store = CourierStore(directory: directory)
    XCTAssertNil(try store.read())
    try store.write("first")
    XCTAssertEqual(try store.read(), "first")
    try store.write("second")
    XCTAssertEqual(try CourierStore(directory: directory).read(), "second")
    XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
  }
}
