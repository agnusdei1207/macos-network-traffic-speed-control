import Foundation
import Darwin
import SpeedControlCore

/// dnctl/pfctl을 root로 실행하는 짧은 헬퍼를 관리한다.
/// 사용자 writable 파일을 eval하지 않고, 검증된 프로토콜 문자열만 FIFO로 보낸다.
@MainActor
final class TrafficLimiter: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var lastError: String?

    static let shared = TrafficLimiter()

    private let directory = "/private/var/run/trafficcontrol"
    private var fifoPath: String { directory + "/cmd" }
    private var process: Process?

    /// 관리자 권한으로 실행될 고정 스크립트. 내용에 사용자 입력이 들어가지 않는다.
    /// 초기 대역폭과 앱 PID는 숫자 인자로만 전달한다.
    private nonisolated static let helperScript = #"""
    #!/bin/sh
    set -eu
    dir=/private/var/run/trafficcontrol
    fifo=$dir/cmd
    pidfile=$dir/pid
    owner=$1
    down=$2
    up=$3

    valid() {
      case "$1" in ''|*[!0-9]*) return 1 ;; esac
      [ "$1" -ge 100 ] && [ "$1" -le 1000000 ]
    }

    cleanup() {
      /sbin/pfctl -f /etc/pf.conf 2>/dev/null || true
      /usr/sbin/dnctl -q flush 2>/dev/null || true
      rm -f "$fifo" "$pidfile"
    }
    trap cleanup EXIT
    trap 'exit 0' TERM INT HUP

    valid "$down" && valid "$up" || exit 2

    mkdir -p "$dir"
    chmod 700 "$dir"
    rm -f "$fifo"
    /bin/mkfifo "$fifo"
    /usr/sbin/chown "$owner:wheel" "$fifo"
    /bin/chmod 600 "$fifo"
    echo $$ > "$pidfile"

    /usr/sbin/dnctl pipe 1 config bw "${down}Kbit/s"
    /usr/sbin/dnctl pipe 2 config bw "${up}Kbit/s"
    printf '%s\n' \
      'dummynet in proto { tcp, udp } from any to any pipe 1' \
      'dummynet out proto { tcp, udp } from any to any pipe 2' | /sbin/pfctl -f -
    /sbin/pfctl -e 2>/dev/null || true

    exec 3<>"$fifo"
    while kill -0 "$owner" 2>/dev/null; do
      IFS= read -r line <&3 || continue
      case "$line" in
        EXIT) break ;;
        DOWN\ *)
          value=${line#DOWN }
          if valid "$value"; then
            /usr/sbin/dnctl pipe 1 config bw "${value}Kbit/s"
          fi
          ;;
        UP\ *)
          value=${line#UP }
          if valid "$value"; then
            /usr/sbin/dnctl pipe 2 config bw "${value}Kbit/s"
          fi
          ;;
      esac
    done
    """#

    func start(download: Speed, upload: Speed, completion: @escaping (Bool) -> Void) {
        guard !isEnabled else { completion(true); return }
        lastError = nil

        let encoded = Data(Self.helperScript.utf8).base64EncodedString()
        // base64에는 따옴표·백슬래시가 없어 AppleScript 문자열로 안전하게 전달된다.
        let command = "printf %s \(encoded) | /usr/bin/base64 -D | /bin/sh -s -- \(getuid()) \(download.kbps) \(upload.kbps)"
        let appleScript = "do shell script \"\(command)\" with administrator privileges"

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", appleScript]
        task.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        task.standardError = errorPipe
        process = task

        do {
            try task.run()
        } catch {
            lastError = error.localizedDescription
            completion(false)
            return
        }

        let fifoPath = self.fifoPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var ready = false
            for _ in 0..<150 { // 관리자 암호 입력 대기 최대 15초
                if FileManager.default.fileExists(atPath: fifoPath) { ready = true; break }
                if !task.isRunning { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard !ready else {
                DispatchQueue.main.async { completion(true) }
                return
            }
            let output = String(
                data: errorPipe.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            )?.trimmingCharacters(in: .whitespacesAndNewlines)

            DispatchQueue.main.async { [weak self] in
                guard let self else { completion(false); return }
                self.process = nil
                self.lastError = output.map { $0.isEmpty ? "관리자 권한 요청이 취소되었습니다." : $0 }
                    ?? "헬퍼를 시작하지 못했습니다."
                completion(false)
            }
        }
    }

    func send(_ command: LimiterCommand) {
        guard isEnabled else { return }
        guard let handle = FileHandle(forWritingAtPath: fifoPath) else {
            lastError = "헬퍼가 응답하지 않습니다."
            return
        }
        do {
            try handle.write(contentsOf: Data(command.wireText.utf8))
        } catch {
            lastError = error.localizedDescription
        }
        try? handle.close()
    }

    func stop(completion: @escaping () -> Void) {
        guard isEnabled else { completion(); return }
        send(.exit)
        let fifoPath = self.fifoPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for _ in 0..<20 {
                if !FileManager.default.fileExists(atPath: fifoPath) { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            DispatchQueue.main.async { [weak self] in
                self?.process = nil
                self?.isEnabled = false
                completion()
            }
        }
    }

    deinit {
        Self.shutdown()
    }

    /// 앱 종료 시 main actor 밖에서도 호출할 수 있는 최소 정리 경로.
    nonisolated static func shutdown() {
        let fifo = "/private/var/run/trafficcontrol/cmd"
        try? LimiterCommand.exit.wireText.write(toFile: fifo, atomically: false, encoding: .utf8)
    }
}
