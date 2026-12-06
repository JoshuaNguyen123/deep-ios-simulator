import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The host and monitor can run in different processes. Keep the ownership
/// check, the store mutation and the ownership update in one critical section.
/// Only the monitoring registration ID is written to the shared directory.
struct FocusShieldLease {
    let directory: URL

    private var ownerFile: URL { directory.appendingPathComponent("focus-shield-owner") }

    var hasOwner: Bool { FileManager.default.fileExists(atPath: ownerFile.path) }

    func install(owner: String, apply: () throws -> Void) throws {
        try withLock { url in
            try owner.write(to: url, atomically: true, encoding: .utf8)
            try apply()
        }
    }

    func release(owner: String?, clear: () -> Void) throws {
        try withLock { url in
            if let owner {
                do {
                    guard try String(contentsOf: url, encoding: .utf8) == owner else { return }
                } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
                    return
                }
            }
            clear()
            do {
                try FileManager.default.removeItem(at: url)
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError {
                // Already released.
            }
        }
    }

    private func withLock(_ action: (URL) throws -> Void) throws {
        let file = open(directory.appendingPathComponent("focus-shield.lock").path, O_CREAT | O_RDWR, 0o600)
        guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(file) }
        while flock(file, LOCK_EX) != 0 {
            if errno != EINTR { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        defer { flock(file, LOCK_UN) }
        try action(ownerFile)
    }
}
