import Foundation

/// 与服务端 /ws/app 的实时通道：同一套协议，Android / iOS 共用
@MainActor
final class RealtimeClient {
    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var reconnectDelay: TimeInterval = 2
    private var closedByUser = false
    private var deviceId: String?

    var onEvent: ((WsEvent) -> Void)?
    var onStateChange: ((Bool) -> Void)?

    func connect(deviceId: String?) {
        closedByUser = false
        self.deviceId = deviceId
        open()
    }

    func switchDevice(_ id: String?) {
        guard id != deviceId else { return }
        deviceId = id
        guard let id, !id.isEmpty, let task else { return }
        task.send(.string(#"{"type":"subscribe","device_id":"\#(id)"}"#)) { _ in }
    }

    func disconnect() {
        closedByUser = true
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        onStateChange?(false)
    }

    private func open() {
        guard let token = SettingsStore.shared.token, !token.isEmpty else { return }
        let base = APIClient.shared.baseURL
        var comps = URLComponents(url: base.appendingPathComponent("ws/app"), resolvingAgainstBaseURL: false)
        comps?.scheme = base.scheme == "https" ? "wss" : "ws"
        var items = [URLQueryItem(name: "token", value: token)]
        if let deviceId, !deviceId.isEmpty {
            items.append(URLQueryItem(name: "device_id", value: deviceId))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return }

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: config, delegate: TLSTrustDelegate(), delegateQueue: nil)
        self.session = session

        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()
        onStateChange?(true)
        receiveLoop(task)
        startPing(task)
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            Task { @MainActor in
                switch result {
                case .success(let message):
                    self.reconnectDelay = 2
                    switch message {
                    case .string(let text): self.handle(text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) { self.handle(text) }
                    @unknown default: break
                    }
                    self.receiveLoop(task)
                case .failure:
                    self.onStateChange?(false)
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func startPing(_ task: URLSessionWebSocketTask) {
        Task { @MainActor [weak self] in
            while let self, self.task === task {
                try? await Task.sleep(nanoseconds: 25 * 1_000_000_000)
                if self.task !== task { break }
                task.send(.string(#"{"type":"ping"}"#)) { _ in }
            }
        }
    }

    private func scheduleReconnect() {
        guard !closedByUser else { return }
        task?.cancel()
        task = nil
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 1.6, 20)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !self.closedByUser else { return }
            // 需要重新拿最新 token 与设备
            self.open()
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        let decoder = JSONDecoder()

        switch type {
        case "hello":
            onEvent?(.hello(obj["server_time"] as? String))
        case "pong":
            onEvent?(.pong)
        case "status":
            if let id = obj["device_id"] as? String, let online = obj["online"] as? Bool {
                onEvent?(.status(deviceId: id, online: online))
            }
        case "alarm":
            if let payload = obj["data"],
               let data = try? JSONSerialization.data(withJSONObject: payload),
               let alarm = try? decoder.decode(Alarm.self, from: data) {
                onEvent?(.alarm(alarm))
            }
        case "snapshot":
            guard let id = obj["device_id"] as? String,
                  let payload = obj["data"],
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let snapshot = try? decoder.decode(Snapshot.self, from: data) else { return }
            onEvent?(.snapshot(SnapshotEvent(deviceId: id,
                                             deviceName: obj["device_name"] as? String,
                                             online: obj["online"] as? Bool ?? true,
                                             receivedAt: obj["received_at"] as? String,
                                             data: snapshot)))
        default:
            onEvent?(.unknown)
        }
    }
}
