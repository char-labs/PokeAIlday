import Foundation
import Testing
import DesktopPetWindow

struct SingleInstanceLockTests {
    @Test func onlyOneOwnerAndFailedAttemptDoesNotReleaseOwner() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("instance.lock")
        var first = try SingleInstanceLock(at: url)
        #expect(first != nil)
        #expect(try SingleInstanceLock(at: url) == nil)
        #expect(try SingleInstanceLock(at: url) == nil)
        first = nil
        #expect(FileManager.default.fileExists(atPath: url.path))
        let restarted = try SingleInstanceLock(at: url)
        #expect(restarted != nil)
        try withExtendedLifetime(restarted) { () throws -> Void in
            let duplicate = try SingleInstanceLock(at: url)
            #expect(duplicate == nil)
        }
    }

    @Test func invalidLockLocationFailsInsteadOfRunningUnprotected() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: (any Error).self) { try SingleInstanceLock(at: directory) }
    }
}
