#if os(macOS) || os(Linux)
import Foundation

/// Finds the sjeng executable.
public enum EngineLocator {

    /// An environment variable that points at an sjeng executable, checked first.
    public static let environmentVariable = "SJENG_PATH"

    /// The executable's name.
    public static let executableName = "sjeng"

    /// The places to look, in order:
    /// 1. `SJENG_PATH`.
    /// 2. The app's helper, `Contents/Helpers/sjeng`.
    /// 3. `sjeng` beside the executable, as in a Linux app bundle's `bin/<arch>`.
    /// 4. `libexec/sjeng` beside the executable's directory, for an installed Linux build.
    /// 5. `sjeng` on `PATH`.
    /// 6. `/usr/games/sjeng`, where Debian's package installs it.
    public static func candidates(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [URL] {
        var urls = [URL]()
        if let path = environment[environmentVariable], !path.isEmpty {
            urls.append(URL(fileURLWithPath: path))
        }
        urls.append(bundle.bundleURL.appendingPathComponent("Contents/Helpers/\(executableName)"))
        if let executable = bundle.executableURL {
            urls.append(executable.deletingLastPathComponent().appendingPathComponent(executableName))
            urls.append(
                executable
                    .deletingLastPathComponent()
                    .deletingLastPathComponent()
                    .appendingPathComponent("libexec/\(executableName)")
            )
        }
        for directory in (environment["PATH"] ?? "").split(separator: ":") where !directory.isEmpty {
            urls.append(URL(fileURLWithPath: String(directory)).appendingPathComponent(executableName))
        }
        urls.append(URL(fileURLWithPath: "/usr/games/\(executableName)"))
        return urls
    }

    /// The first candidate that is an executable file, if any.
    public static func locate(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        candidates(bundle: bundle, environment: environment).first { url in
            fileManager.isExecutableFile(atPath: url.path)
        }
    }
}
#endif
