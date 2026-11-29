import Foundation
import ClipCore

@MainActor
enum CLIInstaller {
    static var executable: URL {
        Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/flux")
            : Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("flux")
    }
    static var candidates: [URL] { [URL(fileURLWithPath: "/usr/local/bin/flux"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/flux")] }
    static var status: String {
        if let match = candidates.first(where: { $0.resolvingSymlinksInPath() == executable.resolvingSymlinksInPath() }) { return "Linked at \(match.path)" }
        return "CLI link is missing or points to another build."
    }
    static func install() throws -> String {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: executable.path) else { throw DatabaseError(message: "Build the flux executable first.") }
        let target = candidates.first { fm.isWritableFile(atPath: $0.deletingLastPathComponent().path) } ?? candidates[1]
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) || (try? fm.destinationOfSymbolicLink(atPath: target.path)) != nil {
            guard (try? fm.destinationOfSymbolicLink(atPath: target.path)) != nil else { throw DatabaseError(message: "\(target.path) is an existing file. Move it aside before installing the link.") }
            try fm.removeItem(at: target)
        }
        try fm.createSymbolicLink(at: target, withDestinationURL: executable)
        return "Linked at \(target.path). Ensure \(target.deletingLastPathComponent().path) is in PATH."
    }
}
