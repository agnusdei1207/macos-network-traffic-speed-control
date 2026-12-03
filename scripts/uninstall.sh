#!/bin/bash
# 정리의 단일 정본. /etc/pf.conf와 다른 dummynet 파이프는 수정하지 않는다.
set -euo pipefail

if [ "${TC_TEST:-0}" = "1" ]; then
  dir=${TC_DIR:?TC_DIR is required in test mode}
  pfctl=${TC_PFCTL:?TC_PFCTL is required in test mode}
  dnctl=${TC_DNCTL:?TC_DNCTL is required in test mode}
else
  dir=/private/var/run/trafficcontrol
  pfctl=/sbin/pfctl
  dnctl=/usr/sbin/dnctl
fi

anchor=com.agnusdei.trafficcontrol
default_app=/Applications/TrafficControl.app
app=$default_app
yes=0
root_only=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --yes) yes=1 ;;
    --root-only) root_only=1 ;;
    --app)
      [ "$#" -ge 2 ] || { echo "삭제 대상 경로가 없습니다." >&2; exit 2; }
      app=$2
      shift
      ;;
    *) echo "알 수 없는 옵션: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$yes" -ne 1 ] && [ -t 0 ]; then
  printf 'Traffic Control의 제한 규칙과 임시 상태만 정리합니다. 계속할까요? [y/N] '
  read -r answer || exit 1
  case "$answer" in y|Y|yes|YES|Yes) ;; *) echo "취소했습니다."; exit 0 ;; esac
fi

root_work() {
  if [ -L "$dir" ] || { [ -e "$dir" ] && [ ! -d "$dir" ]; }; then
    echo "안전하지 않은 상태 경로입니다. 변경하지 않았습니다." >&2
    return 4
  fi

  # Older releases loaded a replacement main ruleset and stored it as pf.conf.
  # Do not silently restore that legacy global state or flush its shared pipes.
  if [ -f "$dir/pf.conf" ] && [ ! -f "$dir/anchor.conf" ]; then
    echo "이전 버전의 전역 PF 상태가 발견됐습니다. 안전을 위해 자동 정리를 중단했습니다." >&2
    echo "현재 /etc/pf.conf와 활성 ruleset을 관리자에게 확인받으세요." >&2
    return 12
  fi

  if [ -d "$dir" ] && [ -f "$dir/pid" ]; then
    read -r pid owner_app owner_uid down up < "$dir/pid" || true
    for field in "${pid:-}" "${owner_app:-}" "${owner_uid:-}" "${down:-}" "${up:-}"; do
      case "$field" in ''|*[!0-9]*)
        echo "헬퍼 PID 파일이 올바르지 않습니다. 시스템 상태를 보존합니다." >&2
        return 13
        ;;
      esac
    done
    if [ -n "${pid:-}" ] && kill -0 "$pid" 2>/dev/null; then
      command_line=$(/bin/ps -p "$pid" -o command= 2>/dev/null || true)
      case "$command_line" in
        *"-s -- $owner_uid $owner_app $down $up"*) ;;
        *)
          echo "PID가 helper 신원과 일치하지 않습니다. 다른 프로세스를 건드리지 않았습니다." >&2
          return 5
          ;;
      esac
      kill -TERM "$pid" 2>/dev/null || true
      for _ in {1..30}; do
        command_line=$(/bin/ps -p "$pid" -o command= 2>/dev/null || true)
        case "$command_line" in *"-s -- $owner_uid $owner_app $down $up"*) ;; *) break ;; esac
        sleep 0.1
      done
      command_line=$(/bin/ps -p "$pid" -o command= 2>/dev/null || true)
      case "$command_line" in
        *"-s -- $owner_uid $owner_app $down $up"*)
        echo "헬퍼가 종료되지 않아 시스템 규칙을 건드리지 않았습니다." >&2
        return 5
        ;;
      esac
    fi
  fi

  # Stale cleanup only flushes this app's anchor. Delete a pipe only when
  # our currently loaded anchor explicitly references that exact pipe ID.
  rules=$("$pfctl" -a "$anchor" -sr 2>/dev/null) || {
    echo "앱 PF anchor를 조회하지 못했습니다. 상태를 보존합니다." >&2
    return 7
  }
  if printf '%s\n' "$rules" | grep -q .; then
    pipe_ids=$(printf '%s\n' "$rules" |
      sed -nE 's/.*pipe[[:space:]]+([0-9]+).*/\1/p' | sort -nu)
    "$pfctl" -a "$anchor" -F all 2>/dev/null || {
      echo "앱 PF anchor를 제거하지 못했습니다. 상태를 보존합니다." >&2
      return 8
    }
    remaining=$("$pfctl" -a "$anchor" -sr 2>/dev/null) || {
      echo "앱 PF anchor 제거 여부를 확인하지 못했습니다." >&2
      return 9
    }
    if printf '%s\n' "$remaining" | grep -q .; then
      echo "앱 PF anchor 규칙이 남아 있어 상태를 보존합니다." >&2
      return 10
    fi
    while IFS= read -r pipe; do
      case "$pipe" in ''|*[!0-9]*) continue ;; esac
      [ "$pipe" -ge 10000 ] && [ "$pipe" -le 59999 ] || continue
      "$dnctl" pipe "$pipe" delete 2>/dev/null || true
      pipe_list=$("$dnctl" list 2>/dev/null) || {
        echo "dummynet pipe 상태를 확인하지 못했습니다. 상태를 보존합니다." >&2
        return 11
      }
      if printf '%s\n' "$pipe_list" | grep -E "(^|[[:space:]])0*$pipe:" >/dev/null; then
        echo "전용 pipe $pipe 제거를 확인하지 못했습니다. 상태를 보존합니다." >&2
        return 11
      fi
    done <<< "$pipe_ids"
  elif [ -f "$dir/pipe_ids" ]; then
    # Without an active anchor, a pipe ID may have been reused by another
    # dummynet client. Keep it rather than risk deleting somebody else's pipe.
    echo "앱 anchor가 없어 고아 pipe ID는 안전을 위해 보존합니다: $(cat "$dir/pipe_ids")"
  fi

  if [ -d "$dir" ]; then
    rm -f "$dir/cmd" "$dir/pid" "$dir/ready" \
      "$dir/anchor.conf" "$dir/watchdog" "$dir/pipe_ids" "$dir/cleanup_failed"
    rmdir "$dir" 2>/dev/null || {
      echo "상태 디렉터리에 예상하지 못한 파일이 있어 보존했습니다." >&2
      return 6
    }
  fi
}

validate_app_path() {
  case "$app" in
    /*.app) ;;
    *) echo "앱 경로는 절대 경로의 .app 디렉터리여야 합니다." >&2; return 1 ;;
  esac
  [ "$app" != "/" ] && [ "$app" != "$HOME" ] &&
    [ -d "$app" ] && [ ! -L "$app" ] &&
    [ -f "$app/Contents/Info.plist" ] &&
    grep -A1 '<key>CFBundleIdentifier</key>' "$app/Contents/Info.plist" |
      grep -q '<string>com.agnusdei1207.trafficcontrol</string>'
}

if [ "$root_only" -eq 0 ] && [ -e "$app" ]; then
  validate_app_path || exit 2
fi

move_app_to_trash() {
  [ -d "$app" ] || { echo "앱 번들이 없어 이동을 건너뜁니다."; return 0; }
  validate_app_path || return 2
  trash="$HOME/.Trash"
  mkdir -p "$trash"
  name=$(basename "$app")
  dest="$trash/$name"
  if [ -e "$dest" ]; then
    dest="$trash/${name%.app} $(date +%Y%m%d%H%M%S).app"
  fi
  /bin/mv "$app" "$dest"
  echo "앱을 휴지통으로 이동: $dest"
  if command -v defaults >/dev/null 2>&1; then
    defaults delete com.agnusdei1207.trafficcontrol 2>/dev/null || true
    echo "앱 설정을 제거했습니다."
  fi
}

verify() {
  rules=$("$pfctl" -a "$anchor" -sr 2>/dev/null) || {
    echo "우리 anchor를 확인하지 못했습니다."
    return 1
  }
  if printf '%s\n' "$rules" | grep -q .; then
    echo "우리 anchor 규칙: 남음 (확인 필요)"
    return 1
  fi
  echo "우리 anchor 규칙: 없음"
  if [ -e "$dir" ]; then
    echo "상태 디렉터리: 남음 (확인 필요)"
    return 1
  fi
  echo "상태 디렉터리: 없음"
}

if [ "$(id -u)" -ne 0 ]; then
  # Pass the script path as an osascript argument; never interpolate it into code.
  script_path=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
  /usr/bin/osascript - "$script_path" <<'APPLESCRIPT'
on run argv
  set scriptPath to item 1 of argv
  do shell script "/bin/bash " & quoted form of scriptPath & " --yes --root-only" with administrator privileges
end run
APPLESCRIPT
  if [ "$root_only" -eq 0 ]; then move_app_to_trash; fi
  verify
  exit $?
fi

root_work
if [ "$root_only" -eq 0 ]; then move_app_to_trash; verify; fi
