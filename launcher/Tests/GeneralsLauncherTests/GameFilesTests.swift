import XCTest
@testable import GeneralsLauncher

final class GameFilesTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func add(_ path: String) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
    }

    func testFindsBothGamesSideBySide() throws {
        try add("Zero Hour/INIZH.big"); try add("Generals/INI.big")
        let files = GameFiles.find(in: root)
        XCTAssertEqual(files.zeroHour?.lastPathComponent, "Zero Hour")
        XCTAssertEqual(files.generals?.lastPathComponent, "Generals")
        XCTAssertNil(files.missing(for: .both))
    }

    func testFindsGeneralsNestedInZeroHourWithOtherLetterCase() throws {
        try add("inizh.BIG"); try add("ZH_Generals/ini.BIG")
        let files = GameFiles.find(in: root)
        XCTAssertEqual(files.zeroHour?.lastPathComponent, root.lastPathComponent)
        XCTAssertEqual(files.generals?.lastPathComponent, "ZH_Generals")
    }

    func testReportsWhatIsMissing() throws {
        try add("Generals/INI.big")
        let files = GameFiles.find(in: root)
        XCTAssertTrue(files.has(.generals))
        XCTAssertFalse(files.has(.zerohour))
        XCTAssertFalse(files.has(.both))
    }

    func testParsesScriptOutput() {
        let items = Requirement.parse("OK|cmake|CMake|Installed|\nnoise\nMISSING|xcode|Xcode|Not found|https://example.com\n")
        XCTAssertEqual(items.map(\.isInstalled), [true, false])
        XCTAssertEqual(items[1].fix, "https://example.com")
        XCTAssertEqual(Choice.parse("ABC|My iPad (iPad mini)\n").first?.name, "My iPad (iPad mini)")
    }
}
