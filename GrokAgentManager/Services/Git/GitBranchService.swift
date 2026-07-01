import Foundation

enum GitBranchService {
    static func currentBranch(cwd: URL) async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", cwd.path, "rev-parse", "--abbrev-ref", "HEAD"]

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return nil
            }

            guard process.terminationStatus == 0 else {
                return nil
            }

            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            let branch = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let branch, !branch.isEmpty, branch != "HEAD" else {
                return nil
            }
            return branch
        }.value
    }
}