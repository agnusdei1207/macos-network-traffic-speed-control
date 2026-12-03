#!/bin/bash
# 완전 삭제의 단일 정본. 같은 파일이 앱의 Contents/Resources/uninstall.sh로 번들된다.
# /etc/pf.conf는 읽기만 하고, 우리 anchor·파이프·상태 디렉터리만 정리한다.
set -euo pipefail

anchor="com.agnusdei.trafficcontrol"
dir="/private/var/run/trafficcontrol"
app="/Applications/TrafficControl.app"

yes=0
root_only=0
for arg in "$@"; do
  if [ "$arg" = "--yes" ]; then yes=1; fi
  if [ "$arg" = "--root-only" ]; then root_only=1; fi
done

if [ "$yes" -ne 1 ] && [ -t 0 ]; then
  printf '헬퍼와 pf 규칙을 정리하고 앱을 휴지통으로 옮깁니다. 계속할까요? [y/N] '
  read -r answer || exit 1
  case "$answer" in
    y|Y|yes|YES|Yes) ;;
    *) echo "취소했습니다."; exit 0 ;;
  esac
fi

self_dir="$(cd "$(dirname "$0")" && pwd)"
self_path="$self_dir/$(basename "$0")"

root_work() {
  if [ -f "$dir/pid" ]; then
    pid="$(cat "$dir/pid" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      if [ -p "$dir/cmd" ]; then
        printf 'EXIT\n' > "$dir/cmd" 2>/dev/null || true
      fi
      for _ in 1 2 3 4 5 6; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.5
      done
      if kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
      fi
    fi
  fi

  # 우리 흔적이 있을 때만 건드린다. 다른 dummynet 파이프는 남긴다.
  ours=0
  if [ -d "$dir" ]; then ours=1; fi
  if /sbin/pfctl -a "$anchor" -sr 2>/dev/null | /usr/bin/grep -q .; then
    ours=1
  fi
  if [ "$ours" -eq 1 ]; then
    /sbin/pfctl -a "$anchor" -F all 2>/dev/null || true
    /sbin/pfctl -f /etc/pf.conf 2>/dev/null || true
    /usr/sbin/dnctl pipe 1 delete 2>/dev/null || true
    /usr/sbin/dnctl pipe 2 delete 2>/dev/null || true
  fi
  rm -f "$dir/cmd" "$dir/pid" "$dir/pf.conf" "$dir/pf_was_enabled" "$dir/anchor.conf" 2>/dev/null || true
  rmdir "$dir" 2>/dev/null || true
}

user_work() {
  if [ -d "$app" ]; then
    dest="$HOME/.Trash/TrafficControl.app"
    if [ -e "$dest" ]; then
      dest="$HOME/.Trash/TrafficControl $(date +%Y%m%d%H%M%S).app"
    fi
    /bin/mv "$app" "$dest"
    echo "앱을 휴지통으로 이동: $dest"
  else
    echo "앱이 /Applications에 없어 이동을 건너뜁니다."
  fi
}

verify() {
  rules="$(/sbin/pfctl -a "$anchor" -sr 2>/dev/null | /usr/bin/wc -l | tr -d ' ')"
  echo "우리 anchor 규칙 수: ${rules:-0}"
  if /usr/sbin/dnctl list 2>/dev/null | /usr/bin/grep -Eq '^[[:space:]]*00[12]:|pipe [12]:'; then
    echo "dnctl pipe 1·2 흔적: 있음 (확인 필요)"
  else
    echo "dnctl pipe 1·2 흔적: 없음"
  fi
  if [ -d "$dir" ]; then
    echo "상태 디렉터리: 남음 (확인 필요)"
  else
    echo "상태 디렉터리: 없음"
  fi
}

if [ "$(id -u)" -eq 0 ]; then
  root_work
  if [ "$root_only" -eq 0 ]; then
    user_work
    verify
  fi
  exit 0
fi

# 관리자 권한 요청은 한 번만. 승격된 프로세스는 루트 작업만 하고 앱 이동은 사용자 몫이다.
quoted="$(printf '%s' "$self_path" | /usr/bin/sed "s/'/'\\\\''/g")"
/usr/bin/osascript -e "do shell script \"/bin/bash '$quoted' --yes --root-only\" with administrator privileges"
user_work
verify
