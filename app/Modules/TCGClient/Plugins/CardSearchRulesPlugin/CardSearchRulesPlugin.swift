import Foundation
import PackagePlugin

@main
struct CardSearchRulesPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let link = context.package.directoryURL
            .appending(path: "Sources/TCGClient/Search/card-search-rules.json")
        let source = link.resolvingSymlinksInPath()
        let output = context.pluginWorkDirectoryURL.appending(path: "GeneratedCardSearchRules.swift")
        return [
            .buildCommand(
                displayName: "Embed shared card search rules",
                executable: try context.tool(named: "EmbedCardSearchRules").url,
                arguments: [link.path(), output.path()],
                inputFiles: [link, source],
                outputFiles: [output]
            )
        ]
    }
}
