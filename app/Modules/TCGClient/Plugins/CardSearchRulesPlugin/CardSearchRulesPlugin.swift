import Foundation
import PackagePlugin

/// Runs the generator for the typed search rules that SwiftPM compiles into TCGClient.
///
/// The package manifest embeds the symlinked JSON in the host tool.
/// The tool writes Swift regex literals into the plugin's build directory so
/// the compiler checks their syntax and capture types during the build.
@main
struct CardSearchRulesPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let output = context.pluginWorkDirectoryURL.appending(path: "GeneratedCardSearchRules.swift")
        return [
            .buildCommand(
                displayName: "Embed shared card search rules",
                executable: try context.tool(named: "EmbedCardSearchRules").url,
                arguments: [output.path()],
                outputFiles: [output]
            )
        ]
    }
}
