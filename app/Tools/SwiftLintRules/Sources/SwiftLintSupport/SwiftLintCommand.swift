import Foundation
import SwiftParser
import SwiftSyntax

public struct LintDiagnostic {
    let position: AbsolutePosition
    let message: String

    public init(position: AbsolutePosition, message: String) {
        self.position = position
        self.message = message
    }
}

public enum SwiftLintCommand {
    public enum Scope {
        case allFiles, productionAppSources

        package func includes(_ file: URL) -> Bool {
            switch self {
            case .allFiles:
                true
            case .productionAppSources:
                Self.isProductionAppSource(file)
            }
        }

        private static func isProductionAppSource(_ file: URL) -> Bool {
            let components = file.pathComponents
            guard let app = components.lastIndex(of: "app") else { return false }
            let relative = components.dropFirst(app + 1)
            return relative.first == "TCG"
                || (relative.first == "Modules" && relative.dropFirst(2).first == "Sources")
        }
    }

    public static func run(name: String, scope: Scope, inspect: (SourceFileSyntax) -> [LintDiagnostic]) {
        runWithPath(name: name, scope: scope) { tree, _ in inspect(tree) }
    }

    public static func runWithPath(
        name: String,
        scope: Scope,
        inspect: (SourceFileSyntax, String) -> [LintDiagnostic]
    ) {
        let paths = CommandLine.arguments.dropFirst()
        guard !paths.isEmpty else {
            writeError("Usage: \(name) <file-or-directory> ...")
            exit(2)
        }

        var failed = false
        for path in paths {
            do {
                let files = try swiftFiles(at: URL(filePath: path)).filter(scope.includes)
                for file in files {
                    for diagnostic in diagnostics(in: file, inspect: { inspect($0, file.path) }) {
                        writeError(diagnostic)
                        failed = true
                    }
                }
            } catch {
                writeError("\(path):1:1: error: Cannot list Swift sources: \(error.localizedDescription)")
                failed = true
            }
        }
        exit(failed ? 1 : 0)
    }

    private static func diagnostics(in file: URL, inspect: (SourceFileSyntax) -> [LintDiagnostic]) -> [String] {
        do {
            let source = try String(contentsOf: file, encoding: .utf8)
            return diagnostics(in: source, file: file.path, inspect: inspect)
        } catch {
            return ["\(file.path):1:1: error: Cannot read Swift source: \(error.localizedDescription)"]
        }
    }

    public static func diagnostics(
        in source: String,
        file: String,
        inspect: (SourceFileSyntax) -> [LintDiagnostic]
    ) -> [String] {
        let tree = Parser.parse(source: source)
        let locations = SourceLocationConverter(fileName: file, tree: tree)
        let diagnostics = inspect(tree)
        return diagnostics.map { diagnostic in
            let location = locations.location(for: diagnostic.position)
            return "\(file):\(location.line):\(location.column): error: \(diagnostic.message)"
        }
    }

    private static func swiftFiles(at url: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let values = try url.resourceValues(forKeys: keys)
        guard values.isSymbolicLink != true else { return [] }
        guard values.isDirectory == true else { return url.pathExtension == "swift" ? [url] : [] }
        guard url.lastPathComponent != "node_modules" else { return [] }

        let children = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )
        return try children.sorted { $0.path < $1.path }.flatMap { try swiftFiles(at: $0) }
    }

    private static func writeError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
