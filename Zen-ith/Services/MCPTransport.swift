import Foundation
import Network

// ユーザー専用の一時ディレクトリ内で、1 接続につき 1 リクエストを扱う。
enum MCPTransport {
    private static let path: String = {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let size = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard size > 0, size <= buffer.count else { return "" }
        return String(decoding: buffer.prefix(size - 1).map { UInt8(bitPattern: $0) }, as: UTF8.self) + "zen-ith-mcp.sock"
    }()
    @MainActor private static var listener: NWListener?

    @MainActor static func start(scanner: ScannerViewModel) {
        guard !path.isEmpty else { return }
        do {
            listener = try makeListener(path: path) { data in
                await MCPServer.call(data, scanner: scanner, defaults: .standard)
            }
            listener?.start(queue: .global())
        } catch {
            NSLog("MCP: %@", error.localizedDescription)
        }
    }

    typealias Handler = @MainActor @Sendable (Data) async -> Data

    static func makeListener(path: String, handler: @escaping Handler) throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .unix(path: path)
        // NWListener が非同期に bind するまで、別プロセスの同時起動を排他する。
        let fd = open(path + ".lock", O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let lock = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        if lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFSOCK {
            do {
                let active = try connectSocket(path: path)
                try active.close()
                throw POSIXError(.EADDRINUSE)
            } catch let error as POSIXError where error.code == .ECONNREFUSED {
                // 接続が拒否された古いソケットだけを除去する。
                guard unlink(path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            }
        }
        let server = try NWListener(using: parameters)
        server.stateUpdateHandler = { state in
            switch state {
            case .ready, .cancelled: try? lock.close()
            case .failed(let error):
                try? lock.close()
                NSLog("MCP: %@", error.localizedDescription)
            default: break
            }
        }
        server.newConnectionHandler = { connection in
            connection.start(queue: .global())
            receive(connection, data: Data(), handler: handler)
        }
        return server
    }

    private static func receive(_ connection: NWConnection, data: Data, handler: @escaping Handler) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { chunk, _, complete, error in
            var request = data
            if let chunk { request.append(chunk) }
            guard error == nil, request.count <= 1_048_576 else { connection.cancel(); return }
            if let end = request.firstIndex(of: 10) {
                let line = request.prefix(upTo: end)
                Task { @MainActor in
                    let response = await handler(line)
                    connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
                }
            } else if complete {
                connection.cancel()
            } else {
                receive(connection, data: request, handler: handler)
            }
        }
    }

    static func runStdio() {
        signal(SIGPIPE, SIG_IGN)
        while let line = readLine() {
            if let response = MCPServer.respond(Data(line.utf8), forward: { forward($0, path: path) }) {
                FileHandle.standardOutput.write(response + Data([10]))
            }
        }
    }

    private static func connectSocket(path: String) throws -> FileHandle {
        var address = sockaddr_un()
        let bytes = Array(path.utf8) + [UInt8(0)]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let status = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard status == 0 else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            close(fd)
            throw POSIXError(code)
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func forward(_ data: Data, path: String) -> Data? {
        do {
            let handle = try connectSocket(path: path)
            defer { try? handle.close() }
            try handle.write(contentsOf: data + Data([10]))
            return try handle.readToEnd()
        } catch {
            return nil
        }
    }
}
