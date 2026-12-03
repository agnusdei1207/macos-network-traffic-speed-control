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
    /// uid(소유권), appPID(생존 판정), down/up(대역폭)을 분리해 넘긴다.
    private nonisolated static let helperScript = #"""
    #!/bin/sh
    set -eu
    dir=/private/var/run/trafficcontrol
    fifo=$dir/cmd
    pidfile=$dir/pid
    pfconf=$dir/pf.conf
    pfstate=$dir/pf_was_enabled
    anchorconf=$dir/anchor.conf
    anchor=com.agnusdei.trafficcontrol

    uid=$1
    appPID=$2
    down=$3
    up=$4

    valid() {
      case "$1" in ''|*[!0-9]*) return 1 ;; esac
      [ "$1" -ge 100 ] && [ "$1" -le 10000000 ]
    }

    case "$uid" in ''|*[!0-9]*) exit 2 ;; esac
    case "$appPID" in ''|*[!0-9]*) exit 2 ;; esac
    valid "$down" && valid "$up" || exit 2

    cleaned=0
    cleanup() {
      [ "$cleaned" -eq 1 ] && return
      cleaned=1
      trap - EXIT TERM INT HUP
      if [ -n "${watchdog:-}" ]; then kill "$watchdog" 2>/dev/null || true; fi
      /sbin/pfctl -a "$anchor" -F all 2>/dev/null || true
      /sbin/pfctl -f /etc/pf.conf 2>/dev/null || true
      /usr/sbin/dnctl pipe 1 delete 2>/dev/null || true
      /usr/sbin/dnctl pipe 2 delete 2>/dev/null || true
      if [ -f "$pfstate" ] && [ "$(cat "$pfstate")" = no ]; then
        /sbin/pfctl -d 2>/dev/null || true
      fi
      rm -f "$fifo" "$pidfile" "$pfconf" "$pfstate" "$anchorconf" 2>/dev/null || true
      rmdir "$dir" 2>/dev/null || true
    }
    trap cleanup EXIT
    trap 'exit 0' TERM INT HUP

    mkdir -p "$dir"
    # root 소유·목록 비공개. 앱이 FIFO를 쓸 수 있도록 search 비트만 준다.
    chmod 711 "$dir"
    rm -f "$fifo" "$pidfile" "$pfconf" "$pfstate" "$anchorconf"
    /bin/mkfifo "$fifo"
    /usr/sbin/chown "$uid:wheel" "$fifo"
    /bin/chmod 600 "$fifo"
    echo $$ > "$pidfile"

    if /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q "Status: Enabled"; then
      echo yes > "$pfstate"
    else
      echo no > "$pfstate"
    fi

    # /etc/pf.conf는 읽기만 한다. 임시본에 우리 anchor 줄만 덧붙여 로드한다.
    /bin/cat /etc/pf.conf > "$pfconf"
    /usr/bin/printf '\n%s\n%s\n' "dummynet-anchor \"$anchor\"" "anchor \"$anchor\"" >> "$pfconf"
    /usr/bin/printf '%s\n' \
      'dummynet in proto { tcp, udp } from any to any pipe 1' \
      'dummynet out proto { tcp, udp } from any to any pipe 2' > "$anchorconf"

    /sbin/pfctl -a "$anchor" -f "$anchorconf"
    /sbin/pfctl -f "$pfconf"
    /sbin/pfctl -e 2>/dev/null || true
    /usr/sbin/dnctl pipe 1 config bw "${down}Kbit/s"
    /usr/sbin/dnctl pipe 2 config bw "${up}Kbit/s"

    exec 3<>"$fifo"
    (
      while kill -0 "$appPID" 2>/dev/null; do sleep 1; done
      /usr/bin/printf 'EXIT\n' > "$fifo"
    ) &
    watchdog=$!

    while kill -0 "$appPID" 2>/dev/null; do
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
        let command = "printf %s \(encoded) | /usr/bin/base64 -D | /bin/sh -s -- \(getuid()) \(getpid()) \(download.kbps) \(upload.kbps)"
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
                if Self.isFIFO(at: fifoPath) { ready = true; break }
                if !task.isRunning { break }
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
                    self.lastError = output.map { $0.isEmpty ? "관리자 권한 요청이 취소되었습니다." : $0 }
                        ?? "헬퍼를 시작하지 못했습니다."
                    completion(false)
                }
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { completion(true); return }
                // 상태의 단일 정본: 성공 시점에만 켜고, stop 완료 시점에만 끈다.
                self.isEnabled = true
                completion(true)
            }
        }
    }

    func send(_ command: LimiterCommand) {
        guard isEnabled else { return }
        guard let handle = Self.writableHelperHandle() else {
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

    func stop(completion: @escaping () -> Void = {}) {
        guard isEnabled else { completion(); return }
        send(.exit)
        let fifoPath = self.fifoPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var stopped = false
            for _ in 0..<150 { // EXIT 후 최대 15초 대기
                if !Self.isFIFO(at: fifoPath) { stopped = true; break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            if !stopped {
                Self.terminateHelper()
                for _ in 0..<20 {
                    if !Self.isFIFO(at: fifoPath) { stopped = true; break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
            if !stopped {
                // 별도 정리 로직 없이 번들 uninstall.sh의 --root-only 경로를 재사용한다.
                Self.uninstall(rootOnly: true) { _, _ in
                    DispatchQueue.main.async { [weak self] in
                        self?.process = nil
                        self?.isEnabled = false
                        completion()
                    }
                }
                return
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

    /// 앱 종료 시 main actor 밖에서도 호출할 수 있는 정리 경로.
    nonisolated static func shutdown() {
        guard helperIsAlive() else { return }
        if let handle = writableHelperHandle() {
            try? handle.write(contentsOf: Data(LimiterCommand.exit.wireText.utf8))
            try? handle.close()
            return
        }
        // 헬퍼가 떠 있는데 EXIT 전송이 실패하면 같은 번들 스크립트로 폴백한다.
        guard let task = uninstallTask(rootOnly: true) else { return }
        try? task.run()
        task.waitUntilExit()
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
        task.arguments = rootOnly ? [script, "--yes", "--root-only"] : [script, "--yes"]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        return task
    }

    /// 정리되지 않은 헬퍼에 TERM을 보낸다. 헬퍼의 trap이 cleanup을 한 번만 실행한다.
    private nonisolated static func terminateHelper() {
        let pidPath = "/private/var/run/trafficcontrol/pid"
        guard let text = try? String(contentsOfFile: pidPath, encoding: .utf8),
              let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 0 else { return }
        kill(pid, SIGTERM)
    }

    /// FIFO가 실제 파이프이고 헬퍼가 살아 있을 때만 쓰기 핸들을 돌려준다.
    /// 일반 파일이 생기는 일과 블록 쓰기를 막는다.
    private nonisolated static func writableHelperHandle() -> FileHandle? {
        let fifo = "/private/var/run/trafficcontrol/cmd"
        guard isFIFO(at: fifo), helperIsAlive() else { return nil }
        return FileHandle(forWritingAtPath: fifo)
    }

    private nonisolated static func isFIFO(at path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) == 0 else { return false }
        let mode = mode_t(info.st_mode)
        return (mode & mode_t(S_IFMT)) == mode_t(S_IFIFO)
    }

    private nonisolated static func helperIsAlive() -> Bool {
        let pidPath = "/private/var/run/trafficcontrol/pid"
        guard let text = try? String(contentsOfFile: pidPath, encoding: .utf8),
              let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 0 else { return false }
        return kill(pid, 0) == 0
    }
}
