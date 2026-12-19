import AppKit
import Network
import Foundation
import Testing
@testable import Zen_ith

struct MCPTests {
    @Test func protocolMessages() throws {
        func send(_ line: String) throws -> [String: Any]? {
            guard let data = MCPServer.respond(Data(line.utf8), forward: { _ in nil }) else { return nil }
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        let initialized = try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)
        #expect((initialized?["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
        #expect(try send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let listed = try send(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#)
        #expect((listed?["result"] as? [String: Any])?["tools"] as? [[String: Any]] != nil)
        #expect(try send("bad")?["error"] != nil)
    }

    @Test @MainActor func permissionsAndTargets() async throws {
        let key = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(key)
        try Data("test".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        func item(_ id: String, caution: Bool = false, kind: ScanItemTargetKind = .fileSystem) -> ScanItem {
            ScanItem(id: id, name: id, subtitle: "", url: url, sizeBytes: 4, lastModified: Date(),
                     category: .downloads, targetKind: kind, isCaution: caution)
        }
        let scanner = ScannerViewModel(settings: AppSettings(), initialItems: [
            item("a"), item("b", caution: true), item("c", kind: .dockerPrune(.images))
        ])
        func call(_ name: String, _ args: [String: Any]) async throws -> [String: Any] {
            let data = try JSONSerialization.data(withJSONObject: ["name": name, "arguments": args])
            let result = await MCPServer.call(data, scanner: scanner, defaults: defaults)
            return try #require(JSONSerialization.jsonObject(with: result) as? [String: Any])
        }
        #expect(try await call("list_scan_items", [:])["isError"] as? Bool == true)
        defaults.set(true, forKey: "zenith.mcpEnabled")
        let list = try await call("list_scan_items", [:])
        let content = try #require(list["content"] as? [[String: String]])
        let json = try #require(content.first?["text"])
        let page = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(page["total"] as? Int == 3)
        #expect(page["scanID"] as? String == scanner.scanID)
        func rejected(_ ids: [String], scan: String? = nil, confirm: Bool = true) async throws -> Bool {
            let response = try await call("trash_scan_items", [
                "ids": ids, "scanID": scan ?? scanner.scanID, "confirm": confirm
            ])
            return response["isError"] as? Bool == true
        }
        #expect(try await rejected(["a"]))
        defaults.set(true, forKey: "zenith.mcpTrash")
        #expect(try await rejected(["a"], scan: "old"))
        #expect(try await rejected(["a"], confirm: false))
        for ids in [[], ["a", "a"], ["a", "b"], ["c"], ["a", "/unknown"]] {
            #expect(try await rejected(ids))
        }
        #expect(try Data(contentsOf: url) == Data("test".utf8))
        try Data("changed".utf8).write(to: url, options: .atomic)
        #expect(try await rejected(["a"]))
        #expect(scanner.items.count == 3)

        // テスト専用ファイルだけを対象に、成功後の一覧更新と再実行拒否を確認する。
        let fresh = ScannerViewModel(settings: AppSettings(), initialItems: [item("fresh")])
        let originalID = fresh.scanID
        let request = try JSONSerialization.data(withJSONObject: [
            "name": "trash_scan_items",
            "arguments": ["ids": ["fresh"], "scanID": fresh.scanID, "confirm": true]
        ])
        let result = await MCPServer.call(request, scanner: fresh, defaults: defaults)
        #expect(String(decoding: result, as: UTF8.self).contains("moved"))
        #expect(fresh.items.isEmpty)
        #expect(fresh.scanID != originalID)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let retry = await MCPServer.call(request, scanner: fresh, defaults: defaults)
        #expect(String(decoding: retry, as: UTF8.self).contains(#""isError":true"#))
    }
}

extension MCPTests {
    @Test @MainActor func socketRoundTrip() async throws {
        let key = UUID().uuidString
        let path = "/tmp/zen-test-\(key).sock"
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        defaults.set(true, forKey: "zenith.mcpEnabled")
        let scanner = ScannerViewModel(settings: AppSettings(), initialItems: [])
        let server = try MCPTransport.makeListener(path: path) { data in
            await MCPServer.call(data, scanner: scanner, defaults: defaults)
        }
        server.start(queue: .global())
        defer { server.cancel(); unlink(path); unlink(path + ".lock") }
        for _ in 0..<100 where server.state != .ready {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(server.state == .ready)
        #expect(throws: POSIXError.self) {
            _ = try MCPTransport.makeListener(path: path) { _ in Data() }
        }
        let data = await Task.detached {
            MCPTransport.forward(Data(#"{"name":"list_scan_items"}"#.utf8), path: path)
        }.value
        let response = try #require(data)
        #expect(String(decoding: response, as: UTF8.self).contains(scanner.scanID))

        server.cancel()
        for _ in 0..<100 where server.state != .cancelled {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(server.state == .cancelled)
        let replacement = try MCPTransport.makeListener(path: path) { $0 }
        replacement.start(queue: .global())
        defer { replacement.cancel() }
        for _ in 0..<100 where replacement.state != .ready {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(replacement.state == .ready)
    }
}

extension MCPTests {
    @MainActor @Test func mainWindowDockPolicy() {
        let app = NSApplication.shared
        let original = app.activationPolicy()
        defer { app.setActivationPolicy(original) }
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = MainWindowObserver.Observer()
        #expect(app.activationPolicy() == .regular)
        let other = NSWindow()
        other.isReleasedWhenClosed = false
        other.close()
        #expect(app.activationPolicy() == .regular)
        window.close()
        #expect(app.activationPolicy() == .accessory)
    }
}

extension MCPTests {
    @Test @MainActor func pendingScansCoalesceAndPrioritizeSettings() {
        var queue = ScannerViewModel.ScanRequest.Queue()
        #expect(queue.take() == nil)
        queue.enqueue(.scheduled)
        queue.enqueue(.manual)
        queue.enqueue(.manual)
        queue.enqueue(.scheduled)
        #expect(queue.take() == .manual)
        #expect(queue.take() == nil)
        queue.enqueue(.scheduled)
        #expect(queue.take() == .scheduled)
    }

    @Test @MainActor func paginationAfterCleanup() async throws {
        let key = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        defaults.set(true, forKey: "zenith.mcpEnabled")
        // 存在しないテスト用パスは通常の削除処理で一覧からのみ除外される。
        let items = (0..<52).map { index in
            ScanItem(name: String(index), subtitle: "",
                     url: FileManager.default.temporaryDirectory.appendingPathComponent("\(key)-\(index)"),
                     sizeBytes: 1, lastModified: Date(), category: .downloads)
        }
        let scanner = ScannerViewModel(settings: AppSettings(), initialItems: items)
        func pageFailed(_ id: String?) async throws -> Bool {
            var args: [String: Any] = ["offset": 50]
            args["scanID"] = id
            let request = try JSONSerialization.data(withJSONObject: ["name": "list_scan_items", "arguments": args])
            let response = await MCPServer.call(request, scanner: scanner, defaults: defaults)
            let result = try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
            return try #require(result["isError"] as? Bool)
        }
        let firstID = scanner.scanID
        #expect(try await pageFailed(nil))
        #expect(try await !pageFailed(firstID))
        scanner.cleanSingleItem(items[0])
        for _ in 0..<100 where scanner.isCleaning { try await Task.sleep(for: .milliseconds(10)) }
        #expect(scanner.items.count == 51)
        #expect(try await pageFailed(firstID))
        #expect(try await !pageFailed(scanner.scanID))
    }
}
