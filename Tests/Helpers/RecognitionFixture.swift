import Foundation

@main
enum RecognitionFixture {
    static func main() async throws {
        guard CommandLine.arguments.count == 3 else { return }
        let url = URL(fileURLWithPath: CommandLine.arguments[2])
        if url.lastPathComponent.hasPrefix("hang") {
            signal(SIGTERM, SIG_IGN)
            try String(getpid()).write(to: url, atomically: true, encoding: .utf8)
            while true { try await Task.sleep(for: .seconds(60)) }
        }
        if url.lastPathComponent == "overflow" {
            try FileHandle.standardOutput.write(contentsOf: Data(repeating: 65, count: 2_000_000))
            return
        }
        if url.lastPathComponent == "immediate" {
            let json = #"{"requestID":"00000000-0000-0000-0000-000000000001","revision":0,"boxes":[],"truncated":false}"#
            try FileHandle.standardOutput.write(contentsOf: Data(json.utf8))
            return
        }
    }
}
