import Foundation
import PackagePlugin

/// Compiles `Kernels/*.metal` as Core Image kernels (`-fcikernel`, linked with `-cikernel`) into
/// `CIKernels.metallib` in the target's resource bundle. SwiftPM's own Metal rule has no way to
/// pass those flags, so the target excludes `Kernels/` from it.
@main
struct MetalCIKernels: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let target = target as? SourceModuleTarget else { return [] }
        let directory = target.directoryURL.appending(path: "Kernels")
        let sources = ((try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "metal" }.sorted { $0.path() < $1.path() }
        if sources.isEmpty { return [] }
        let work = context.pluginWorkDirectoryURL
        let xcrun = URL(filePath: "/usr/bin/xcrun")
        var airs: [URL] = []
        var commands: [Command] = []
        for source in sources {
            let air = work.appending(path: source.deletingPathExtension().lastPathComponent + ".air")
            airs.append(air)
            commands.append(.buildCommand(
                displayName: "Compiling Core Image kernel \(source.lastPathComponent)",
                executable: xcrun,
                arguments: ["metal", "-c", "-fcikernel", "-o", air.path(), source.path()],
                inputFiles: [source], outputFiles: [air]))
        }
        let lib = work.appending(path: "CIKernels.metallib")
        commands.append(.buildCommand(
            displayName: "Linking CIKernels.metallib",
            executable: xcrun,
            arguments: ["metal", "-fcikernel", "-cikernel", "-o", lib.path()] + airs.map { $0.path() },
            inputFiles: airs, outputFiles: [lib]))
        return commands
    }
}
