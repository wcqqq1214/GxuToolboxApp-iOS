import Darwin
import Foundation

public struct DatabaseBackup: Codable, Sendable {
    public let formatVersion: Int
    public let createdAt: Date
    public let files: [String: Data]

    public static func capture(at url: URL = AppDatabase.fileURL) throws -> Data {
        let source = try DatabaseOpenBackup(database: url).preservedDatabase() ?? url
        let files = try readFiles(at: source)
        guard try readFiles(at: source) == files else { throw CocoaError(.fileReadUnknown) }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(DatabaseBackup(formatVersion: 1, createdAt: .now, files: files))
    }

    private static func readFiles(at url: URL) throws -> [String: Data] {
        var files = [url.lastPathComponent: try Data(contentsOf: url)]
        for suffix in DatabaseOpenBackup.sidecarSuffixes {
            let sidecar = URL(fileURLWithPath: url.path + suffix)
            do {
                files[sidecar.lastPathComponent] = try Data(contentsOf: sidecar)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                continue
            }
        }
        return files
    }
}

struct DatabaseOpenBackup {
    static let sidecarSuffixes = ["-wal", "-shm", "-journal"]

    let database: URL

    private var directory: URL { database.appendingPathExtension("preopen") }
    private var staging: URL { database.appendingPathExtension("preopen-staging") }

    func withLock<T>(_ operation: () throws -> T) throws -> T {
        let lock = database.appendingPathExtension("open-lock")
        let fd = Darwin.open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            let code = errno
            guard code == EINTR else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        }
        return try operation()
    }

    func preservedDatabase() throws -> URL? {
        try exists(directory) ? directory.appending(path: database.lastPathComponent) : nil
    }

    private struct FileFingerprint: Equatable {
        let inode: UInt64
        let size: Int64
        let mtimeSec: Int
        let mtimeNsec: Int
    }

    func create() throws {
        let files = try originalFiles()
        guard !files.isEmpty else { return }
        guard files.first == database else { throw CocoaError(.fileReadCorruptFile) }
        let before = try files.map(fingerprint(of:))

        let fm = FileManager.default
        try removeStaging()
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? removeStaging() }
        for (index, file) in files.enumerated() {
            let destination = staging.appending(path: file.lastPathComponent)
            try fm.copyItem(at: file, to: destination)
            guard try fingerprint(of: destination).size == before[index].size else { throw CocoaError(.fileReadUnknown) }
        }
        guard try originalFiles() == files, try files.map(fingerprint(of:)) == before else {
            throw CocoaError(.fileReadUnknown)
        }
        try fm.moveItem(at: staging, to: directory)
    }

    private func fingerprint(of url: URL) throws -> FileFingerprint {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(fd) }
        var st = stat()
        guard Darwin.fstat(fd, &st) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        return FileFingerprint(inode: st.st_ino, size: st.st_size, mtimeSec: st.st_mtimespec.tv_sec, mtimeNsec: st.st_mtimespec.tv_nsec)
    }

    func finish(archive: Bool) throws {
        guard try preservedDatabase() != nil else { return }
        if archive {
            try FileManager.default.moveItem(at: directory, to: database.appendingPathExtension("recovery-" + UUID().uuidString))
            return
        }
        try removeStaging()
        try FileManager.default.moveItem(at: directory, to: staging)
        try? removeStaging()
    }

    private func originalFiles() throws -> [URL] {
        try ([database] + Self.sidecarSuffixes.map { URL(fileURLWithPath: database.path + $0) }).filter { try exists($0) }
    }

    private func exists(_ url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return false
        }
    }

    private func removeStaging() throws {
        if try exists(staging) { try FileManager.default.removeItem(at: staging) }
    }
}
