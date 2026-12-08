import Foundation
import PackagePlugin

@main
struct AppVersionKitAvailabilityPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let target = target as? SwiftSourceModuleTarget else { return [] }
        let config = context.package.directoryURL.appendingPathComponent("AppVersionKit.json")
        return commands(
            tool: try context.tool(named: "app-availability-check").url,
            directory: context.pluginWorkDirectoryURL, targetName: target.name,
            sources: target.sourceFiles.map(\.url),
            arguments: ["--config", config.path], settingsInputs: [config]
        )
    }

    fileprivate func commands(
        tool: URL, directory: URL, targetName: String, sources: [URL],
        arguments: [String], settingsInputs: [URL]
    ) -> [Command] {
        let swiftFiles = sources.filter { $0.pathExtension == "swift" }
        guard !swiftFiles.isEmpty else { return [] }
        let output = directory.appendingPathComponent("\(targetName)+AppVersionKitAvailability.swift")
        return [.buildCommand(
            displayName: "Check AppVersionKit availability in \(targetName)",
            executable: tool,
            arguments: arguments + ["--output-source", output.path] + swiftFiles.map(\.path),
            inputFiles: swiftFiles + settingsInputs,
            outputFiles: [output]
        )]
    }
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension AppVersionKitAvailabilityPlugin: XcodeBuildToolPlugin {
    func createBuildCommands(context: XcodePluginContext, target: XcodeTarget) throws -> [Command] {
        commands(
            tool: try context.tool(named: "app-availability-check").url,
            directory: context.pluginWorkDirectoryURL, targetName: target.displayName,
            sources: target.inputFiles.map(\.url),
            arguments: ["--xcode-build-settings"], settingsInputs: []
        )
    }
}
#endif
