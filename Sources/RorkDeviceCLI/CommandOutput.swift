import Foundation

/// Routes a command's output either to standard output or to the serving
/// agent's per-request capture.
///
/// Commands run in their own process almost always, and there the functions
/// below write to standard output exactly as before. When the tunnel agent
/// runs a command in-process for the `run` operation, it binds `capture` for
/// the duration of that request, so the command's output becomes the reply
/// payload instead of interleaving with the agent's machine-readable stdout.
/// The binding is a task local, which scopes it to one request even while
/// other requests run concurrently.
enum CommandOutput {
    /// Collects the running command's output while bound, replacing
    /// standard output.
    ///
    /// This is an object and not a closure because of a bug in the Swift 6.3
    /// compiler. In an optimized build, binding a closure to a task local from
    /// async code crashes on macOS 13 and 14. Swift 6.4 has the fix, see
    /// https://github.com/swiftlang/swift/pull/88321.
    @TaskLocal static var capture: RunOutputCapture?

    /// Writes raw bytes to the command's output.
    ///
    /// The label matches `FileHandle.write(contentsOf:)`, which keeps the
    /// call sites in command bodies textually identical to what they
    /// replaced.
    static func write(contentsOf data: Data) throws {
        if let capture {
            capture.append(data)
            return
        }
        try FileHandle.standardOutput.write(contentsOf: data)
    }

    /// Writes one item and a newline to the command's output, matching the
    /// single-argument shape of `Swift.print`.
    ///
    /// Each line is flushed. The C library buffers standard output when it is
    /// a pipe or a file, and a command that is killed loses what it holds.
    static func print(_ item: Any) {
        if let capture {
            capture.append(Data((String(describing: item) + "\n").utf8))
            return
        }
        Swift.print(item)
        fflush(stdout)
    }
}
