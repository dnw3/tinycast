import Foundation

/// Answers the supervisor on a private socket with the same protocol as mihomo.
@main
enum ProxyCoreFixture {
    static let tag = "v9.9.9"
    #if arch(x86_64)
        static let machine = "amd64"
    #else
        static let machine = "arm64"
    #endif

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["-v"] {
            print("Mihomo Meta \(tag) darwin \(machine) with go1.0 fake")
            exit(0)
        }
        guard let socketIndex = arguments.firstIndex(of: "-ext-ctl-unix"), socketIndex + 1 < arguments.count,
            let directoryIndex = arguments.firstIndex(of: "-d"), directoryIndex + 1 < arguments.count
        else { return }
        serve(socket: arguments[socketIndex + 1], directory: arguments[directoryIndex + 1])
    }

    /// `fake-core.json` in the core's directory: `rejectReload` refuses the next config change.
    private static func behaviour(in directory: String) -> [String: Any] {
        guard let data = FileManager.default.contents(atPath: directory + "/fake-core.json") else {
            return [:]
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func serve(socket path: String, directory: String) -> Never {
        unlink(path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(listener, 16) == 0 else { exit(9) }
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { continue }
            answer(client, directory: directory)
            close(client)
        }
    }

    private static func answer(_ client: Int32, directory: String) {
        var data: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let separator = Array("\r\n\r\n".utf8)
        while data.firstRange(of: separator) == nil {
            let count = read(client, &buffer, buffer.count)
            guard count > 0 else { return }
            data += buffer[..<count]
        }
        guard let end = data.firstRange(of: separator),
            let head = String(bytes: data[..<end.lowerBound], encoding: .utf8)
        else { return }
        let lines = head.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ")
        guard request.count >= 2 else { return }
        let length =
            lines.dropFirst().compactMap { line -> Int? in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2, parts[0].lowercased() == "content-length" else { return nil }
                return Int(parts[1].trimmingCharacters(in: .whitespaces))
            }.first ?? 0
        var body = Array(data[end.upperBound...])
        while body.count < length {
            let count = read(client, &buffer, buffer.count)
            guard count > 0 else { break }
            body += buffer[..<count]
        }
        let method = String(request[0])
        let target = String(request[1])
        let log = directory + "/fake-core.requests"
        if let handle = FileHandle(forWritingAtPath: log)
            ?? {
                FileManager.default.createFile(atPath: log, contents: nil)
                return FileHandle(forWritingAtPath: log)
            }()
        {
            handle.seekToEndOfFile()
            handle.write(Data("\(method) \(target)\n".utf8))
            try? handle.close()
        }
        func send(_ status: String, _ json: String) {
            let response =
                "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(json.utf8.count)\r\n"
                + "Connection: close\r\n\r\n" + json
            _ = response.withCString { write(client, $0, strlen($0)) }
        }
        switch (method, target) {
        case ("GET", "/version"):
            send("200 OK", "{\"version\":\"\(tag)\"}")
        case ("PUT", "/configs?force=true"):
            if let reason = behaviour(in: directory)["rejectReload"] as? String {
                send("400 Bad Request", "{\"message\":\"\(reason)\"}")
            } else {
                send("204 No Content", "")
            }
        default:
            send("404 Not Found", "{\"message\":\"not found\"}")
        }
    }
}
