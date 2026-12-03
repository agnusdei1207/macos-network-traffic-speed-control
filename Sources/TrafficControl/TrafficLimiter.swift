import Foundation
import Darwin
import SpeedControlCore

/// dnctl/pfctl을 root로 실행하는 짧은 헬퍼를 관리한다.
/// 사용자 writable 파일을 eval하지 않고, 검증된 프로토콜 문자열만 FIFO로 보낸다.
@MainActor
final class TrafficLimiter: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var isStarting = false
    @Published private(set) var isStopping = false
    @Published private(set) var hasStaleState = false
    @Published private(set) var lastError: String?

    static let shared = TrafficLimiter()

    private let directory = "/private/var/run/trafficcontrol"
    private var fifoPath: String { directory + "/cmd" }
    private var readyPath: String { directory + "/ready" }
    private var process: Process?

    private init() {
        refreshStaleState()
    }

    func refreshStaleState() {
        hasStaleState = FileManager.default.fileExists(atPath: directory) && !Self.helperIsAlive()
    }

    /// 번들 리소스의 단일 헬퍼 정본을 관리자 권한으로 실행한다.
    private nonisolated static func helperScript() -> String? {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("helper.sh")
        let development = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("scripts/helper.sh")
        for url in [bundled, development].compactMap({ $0 }) {
            if let script = try? String(contentsOf: url, encoding: .utf8) { return script }
        }
        return nil
    }

    func start(download: Speed, upload: Speed, completion: @escaping (Bool) -> Void) {
        guard !isEnabled, !isStarting else { completion(isEnabled); return }
        guard !hasStaleState else {
            lastError = "이전 제한 상태가 남아 있습니다. 먼저 정리해 주세요."
            completion(false)
            return
        }
        guard let helperScript = Self.helperScript() else {
            lastError = "권한 헬퍼를 찾지 못했습니다."
            completion(false)
            return
        }
        isStarting = true
        lastError = nil

        let encoded = Data(helperScript.utf8).base64EncodedString()
        // base64에는 따옴표·백슬래시가 없어 AppleScript 문자열로 안전하게 전달된다.
        let command = "printf %s \(encoded) | /usr/bin/base64 -D | /usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -s -- \(getuid()) \(getpid()) \(download.kbps) \(upload.kbps)"
        let appleScript = "do shell script \"\(command)\" with administrator privileges"

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", appleScript]
        task.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        task.standardError = errorPipe
        task.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                self.refreshStaleState()
                if self.isEnabled && !self.isStopping {
                    self.isEnabled = false
                    self.lastError = self.hasStaleState
                        ? "헬퍼가 종료됐지만 제한 정리가 확인되지 않았습니다."
                        : "헬퍼가 종료되어 제한을 해제했습니다."
                }
            }
        }
        process = task

        do {
            try task.run()
        } catch {
            process = nil
            isStarting = false
            lastError = error.localizedDescription
            completion(false)
            return
        }

        let readyPath = self.readyPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var ready = false
            while task.isRunning {
                if Self.fileExists(at: readyPath) { ready = true; break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard ready else {
                let output = String(
                    data: errorPipe.fileHandleForReading.readDataToEndOfFile(),
                    encoding: .utf8
                )?.trimmingCharacters(in: .whitespacesAndNewlines)

                DispatchQueue.main.async { [weak self] in
                    guard let self else { completion(false); return }
                    self.process = nil
                    self.isStarting = false
                    self.refreshStaleState()
                    self.lastError = output.map { $0.isEmpty ? "관리자 권한 요청이 취소되었습니다." : $0 }
                        ?? "헬퍼를 시작하지 못했습니다."
                    completion(false)
                }
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { completion(true); return }
                // 상태의 단일 정본: 성공 시점에만 켜고, stop 완료 시점에만 끈다.
                self.isStarting = false
                self.isEnabled = true
                completion(true)
            }
        }
    }

    func send(_ command: LimiterCommand) {
        guard isEnabled else { return }
        guard let handle = writableHelperHandle() else {
            lastError = "헬퍼가 응답하지 않습니다."
            return
        }
        do {
            try handle.write(contentsOf: Data(command.wireText.utf8))
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        try? handle.close()
    }

    func stop(completion: @escaping () -> Void = {}) {
        guard isEnabled else { completion(); return }
        isStopping = true
        send(.exit)
        let stateDirectory = directory
        let helperProcess = process
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var stopped = false
            for _ in 0..<150 { // EXIT 후 최대 15초 대기
                if helperProcess?.isRunning != true { stopped = true; break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            if stopped {
                // The helper removes its PID just before rmdir; allow that final
                // cleanup window to finish before invoking the recovery path.
                for _ in 0..<20 {
                    if !Self.fileExists(at: stateDirectory) { break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
            let stateRemains = Self.fileExists(at: stateDirectory)
            if !stopped || stateRemains {
                // Cleanup failure is not reported as success; retain visible stale state.
                Self.uninstall(rootOnly: true) { succeeded, output in
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { completion(); return }
                        self.process = nil
                        self.isStopping = false
                        self.isEnabled = false
                        self.refreshStaleState()
                        if !succeeded || self.hasStaleState {
                            self.lastError = output.isEmpty
                                ? "제한 해제를 확인하지 못했습니다. 이전 제한 정리를 실행하세요."
                                : output
                        }
                        completion()
                    }
                }
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.process = nil
                self?.isStopping = false
                self?.isEnabled = false
                self?.refreshStaleState()
                completion()
            }
        }
    }

    deinit {
        Self.shutdown()
    }

    /// 앱 종료 시 main actor 밖에서도 호출할 수 있는 정리 경로.
    nonisolated static func shutdown() {
        guard let handle = shutdownHelperHandle() else { return }
        try? handle.write(contentsOf: Data(LimiterCommand.exit.wireText.utf8))
        try? handle.close()
    }

    private nonisolated static func fileExists(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    /// 번들된 uninstall.sh를 단일 정본으로 실행한다. 성공 여부와 출력을 돌려준다.
    nonisolated static func uninstall(rootOnly: Bool = false, completion: @escaping (Bool, String) -> Void) {
        guard let task = uninstallTask(rootOnly: rootOnly) else {
            completion(false, "번들에서 uninstall.sh를 찾지 못했습니다.")
            return
        }
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output

        do {
            try task.run()
        } catch {
            completion(false, error.localizedDescription)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let ok = task.terminationStatus == 0
            DispatchQueue.main.async { completion(ok, text) }
        }
    }

    /// 번들 uninstall.sh 실행 프로세스. 정리 로직은 스크립트 한 곳에만 둔다.
    private nonisolated static func uninstallTask(rootOnly: Bool) -> Process? {
        guard let script = Bundle.main.resourceURL?.appendingPathComponent("uninstall.sh").path,
              FileManager.default.fileExists(atPath: script) else { return nil }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path
        ]
        if rootOnly {
            task.arguments = [script, "--yes", "--root-only"]
        } else {
            task.arguments = [script, "--yes", "--app", Bundle.main.bundleURL.path]
        }
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        return task
    }

    /// FIFO가 실제 파이프이고 헬퍼가 살아 있을 때만 쓰기 핸들을 돌려준다.
    /// 일반 파일이 생기는 일과 블록 쓰기를 막는다.
    private func writableHelperHandle() -> FileHandle? {
        let fifo = "/private/var/run/trafficcontrol/cmd"
        guard Self.isFIFO(at: fifo),
              process?.isRunning == true,
              let fields = Self.pidFields(at: "/private/var/run/trafficcontrol/pid"),
              fields.appPID == getpid() else { return nil }
        return Self.openFIFO(at: fifo)
    }

    private nonisolated static func shutdownHelperHandle() -> FileHandle? {
        let fifo = "/private/var/run/trafficcontrol/cmd"
        guard isFIFO(at: fifo), helperIsAlive() else { return nil }
        return openFIFO(at: fifo)
    }

    private nonisolated static func openFIFO(at path: String) -> FileHandle? {
        let descriptor = open(path, O_WRONLY | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    private nonisolated static func isFIFO(at path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        let mode = mode_t(info.st_mode)
        return (mode & mode_t(S_IFMT)) == mode_t(S_IFIFO)
    }

    private nonisolated static func helperIsAlive() -> Bool {
        let pidPath = "/private/var/run/trafficcontrol/pid"
        guard let fields = pidFields(at: pidPath),
              fields.appPID == getpid(),
              kill(fields.helperPID, 0) == 0 else { return false }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-p", String(fields.helperPID), "-o", "command="]
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            return false
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0,
              let command = String(data: data, encoding: .utf8) else { return false }
        return command.contains("-s -- \(fields.uid) \(fields.appPID) \(fields.down) \(fields.up)")
    }

    private nonisolated static func pidFields(at path: String) -> (
        helperPID: pid_t, appPID: pid_t, uid: uid_t, down: Int, up: Int
    )? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let fields = text.split(whereSeparator: \.isWhitespace)
        guard fields.count == 5,
              let helperPID = Int32(fields[0]),
              let appPID = Int32(fields[1]),
              let uid = UInt32(fields[2]),
              let down = Int(fields[3]),
              let up = Int(fields[4]),
              helperPID > 0, appPID > 0, uid > 0 else { return nil }
        return (helperPID, appPID, uid, down, up)
    }
}
