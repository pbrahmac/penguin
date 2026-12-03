import Foundation

// Scriptable fake yt-dlp used by integration tests. Behaviour is selected with
// the FAKE_SCENARIO environment variable. Arguments are echoed to stderr when
// FAKE_ECHO_ARGUMENTS=1 so tests can assert on the invocation.
let environment = ProcessInfo.processInfo.environment
let scenario = environment["FAKE_SCENARIO"] ?? "progress"
if environment["FAKE_ECHO_ARGUMENTS"] == "1" {
    FileHandle.standardError.write(Data((CommandLine.arguments.joined(separator: "\u{1F}") + "\n").utf8))
}
switch scenario {
case "silent":
    exit(0)
case "fail":
    FileHandle.standardError.write(Data("ERROR: [youtube] abc: Video unavailable\n".utf8))
    exit(1)
default:
    FileHandle.standardOutput.write(Data("fake output\n".utf8))
    exit(0)
}
