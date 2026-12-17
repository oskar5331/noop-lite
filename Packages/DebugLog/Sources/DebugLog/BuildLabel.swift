import Foundation

/// Which build produced a log: version, CI run number and git commit, stamped into Info.plist by CI
/// (`NoopBuildRun`, `NoopGitCommit`). A local or simulator build has neither and says "dev".
public enum BuildLabel {
    public static func make(version: String?, build: String?, run: String?, commit: String?) -> String {
        let v = clean(version) ?? "?"
        let b = clean(build).map { " (\($0))" } ?? ""
        var parts = ["\(v)\(b)"]
        if let r = clean(run) { parts.append("run \(r)") }
        if let c = clean(commit) { parts.append(String(c.prefix(7))) }
        if parts.count == 1 { parts.append("dev") }
        return parts.joined(separator: " · ")
    }

    /// Unset build settings arrive as "" or as the literal "$(NAME)"; treat both as missing.
    static func clean(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty, !s.hasPrefix("$(") else { return nil }
        return s
    }

    /// The label for the running app.
    public static var current: String {
        let i = Bundle.main.infoDictionary
        return make(version: i?["CFBundleShortVersionString"] as? String, build: i?["CFBundleVersion"] as? String,
                    run: i?["NoopBuildRun"] as? String, commit: i?["NoopGitCommit"] as? String)
    }
}
