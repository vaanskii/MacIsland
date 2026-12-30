import Foundation

/// Small file log at ~/Library/Logs/MacIsland.log. Never pass it notification text or track names.
enum Log {
    private static let queue = DispatchQueue(label: "log")
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MacIsland.log")
    private static let handle: FileHandle? = {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    static func write(_ message: String) {
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(message)\n"
        queue.async { handle?.write(Data(line.utf8)) }
    }
}
