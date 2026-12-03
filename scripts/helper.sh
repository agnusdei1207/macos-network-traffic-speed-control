#!/bin/sh
# Root helper. Only its dedicated PF anchor and dummynet pipes are changed.
set -eu
umask 077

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
down_pipe=
up_pipe=
fifo=$dir/cmd
pidfile=$dir/pid
readyfile=$dir/ready
anchorconf=$dir/anchor.conf
uid=${1-}
app_pid=${2-}
down=${3-}
up=${4-}

valid_number() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  return 0
}

valid_speed() {
  valid_number "$1" || return 1
  [ "$1" -ge 100 ] && [ "$1" -le 10000000 ]
}

valid_number "$uid" && valid_number "$app_pid" &&
  valid_speed "$down" && valid_speed "$up" || exit 2
[ "$uid" -gt 0 ] && [ "$app_pid" -gt 0 ] || exit 2
app_start=$(/bin/ps -p "$app_pid" -o lstart= 2>/dev/null) || exit 2
[ -n "$app_start" ] || exit 2

app_alive() {
  kill -0 "$app_pid" 2>/dev/null || return 1
  current_start=$(/bin/ps -p "$app_pid" -o lstart= 2>/dev/null) || return 1
  [ "$current_start" = "$app_start" ]
}
app_alive || exit 2

# Fail closed: never follow or recursively remove an unexpected path.
if [ -L "$dir" ] || { [ -e "$dir" ] && [ ! -d "$dir" ]; }; then
  echo "trafficcontrol: unsafe state path" >&2
  exit 4
fi
if [ -e "$dir" ]; then
  echo "trafficcontrol: stale state exists; explicit cleanup required" >&2
  exit 5
fi

# Do not enable PF or reload the main ruleset. Require PF to be enabled and
# the dedicated dummynet hook to be present in the currently loaded rules.
pf_info=$("$pfctl" -s info 2>/dev/null) || {
  echo "trafficcontrol: unable to inspect PF state" >&2
  exit 6
}
printf '%s\n' "$pf_info" | grep -q 'Status: Enabled' || {
  echo "trafficcontrol: PF is disabled; refusing to change global firewall state" >&2
  exit 6
}
loaded_rules=$("$pfctl" -sa 2>/dev/null) || {
  echo "trafficcontrol: unable to inspect loaded PF rules" >&2
  exit 7
}
printf '%s\n' "$loaded_rules" |
  grep -F "dummynet-anchor \"$anchor\"" >/dev/null || {
    echo "trafficcontrol: active PF rules lack the required dummynet anchor" >&2
    exit 7
  }

# Pipe IDs are dedicated to this app and must be free before any mutation.
existing_pipes=$("$dnctl" list 2>/dev/null) || {
  echo "trafficcontrol: unable to inspect dummynet pipe IDs" >&2
  exit 8
}
if [ "${TC_TEST:-0}" = "1" ] && [ -n "${TC_TEST_PIPE_BASE:-}" ]; then
  base=$TC_TEST_PIPE_BASE
  valid_number "$base" && [ "$base" -ge 10000 ] && [ "$base" -le 59998 ] || exit 2
  down_pipe=$base
  up_pipe=$((base + 1))
  if printf '%s\n' "$existing_pipes" |
    grep -E "(^|[[:space:]])0*($down_pipe|$up_pipe):" >/dev/null; then
    echo "trafficcontrol: dedicated dummynet pipe ID already exists" >&2
    exit 3
  fi
else
  # PID-derived high-range IDs reduce collisions with other dummynet clients.
  # Probe before creating anything; never reconfigure a pipe we did not create.
  base=$((10000 + ($$ % 50000)))
  attempt=0
  while [ "$attempt" -lt 1000 ]; do
    [ "$base" -le 59998 ] || base=10000
    down_pipe=$base
    up_pipe=$((base + 1))
    if ! printf '%s\n' "$existing_pipes" |
      grep -E "(^|[[:space:]])0*($down_pipe|$up_pipe):" >/dev/null; then
      break
    fi
    base=$((base + 2))
    attempt=$((attempt + 1))
  done
  [ "$attempt" -lt 1000 ] || {
    echo "trafficcontrol: no free dummynet pipe IDs" >&2
    exit 3
  }
fi

mkdir -m 711 "$dir"
chmod 711 "$dir"
mkfifo "$fifo"
chown "$uid" "$fifo"
chmod 600 "$fifo"
printf '%s %s %s %s %s\n' "$$" "$app_pid" "$uid" "$down" "$up" > "$pidfile"
chmod 644 "$pidfile"
printf '%s %s\n' "$down_pipe" "$up_pipe" > "$dir/pipe_ids"
chmod 644 "$dir/pipe_ids"

cleaned=0
down_created=0
up_created=0
anchor_touched=0
watchdog=
cleanup() {
  [ "$cleaned" -eq 1 ] && return
  cleaned=1
  trap - EXIT
  trap '' TERM INT HUP
  echo "trafficcontrol: cleanup" >&2
  if [ -n "$watchdog" ]; then kill "$watchdog" 2>/dev/null || true; fi
  if mkdir "$dir/.cleanup-lock" 2>/dev/null; then
    cleanup_ok=1
    if [ "$anchor_touched" -eq 1 ]; then
      echo "trafficcontrol: flush anchor" >&2
      "$pfctl" -a "$anchor" -F all 2>/dev/null || cleanup_ok=0
      if [ "$cleanup_ok" -eq 1 ]; then
        remaining_rules=$("$pfctl" -a "$anchor" -sr 2>/dev/null) || cleanup_ok=0
        [ -z "$remaining_rules" ] || cleanup_ok=0
      fi
    fi
    if [ "$cleanup_ok" -eq 1 ] && [ "$down_created" -eq 1 ]; then
      echo "trafficcontrol: delete download pipe" >&2
      "$dnctl" pipe "$down_pipe" delete 2>/dev/null || cleanup_ok=0
      if [ "$cleanup_ok" -eq 1 ]; then
        remaining_pipes=$("$dnctl" list 2>/dev/null) || cleanup_ok=0
        if printf '%s\n' "$remaining_pipes" | grep -E "(^|[[:space:]])0*$down_pipe:" >/dev/null; then
          cleanup_ok=0
        fi
      fi
    fi
    if [ "$cleanup_ok" -eq 1 ] && [ "$up_created" -eq 1 ]; then
      echo "trafficcontrol: delete upload pipe" >&2
      "$dnctl" pipe "$up_pipe" delete 2>/dev/null || cleanup_ok=0
      if [ "$cleanup_ok" -eq 1 ]; then
        remaining_pipes=$("$dnctl" list 2>/dev/null) || cleanup_ok=0
        if printf '%s\n' "$remaining_pipes" | grep -E "(^|[[:space:]])0*$up_pipe:" >/dev/null; then
          cleanup_ok=0
        fi
      fi
    fi
    if [ "$cleanup_ok" -eq 1 ]; then
      echo "trafficcontrol: remove state" >&2
      rm -f "$fifo" "$pidfile" "$readyfile" "$anchorconf" "$dir/watchdog" "$dir/pipe_ids" "$dir/cleanup_failed"
    else
      echo "trafficcontrol: cleanup failed; leaving stale state for explicit recovery" >&2
      rm -f "$fifo" "$readyfile" "$dir/watchdog"
      printf 'cleanup failed\n' > "$dir/cleanup_failed"
      chmod 644 "$dir/cleanup_failed"
    fi
    rmdir "$dir/.cleanup-lock" 2>/dev/null || true
    if [ "$cleanup_ok" -eq 1 ]; then rmdir "$dir" 2>/dev/null || true; fi
  else
    # Another cleanup owner is already removing only our resources.
    while [ -d "$dir/.cleanup-lock" ]; do sleep 0.05; done
  fi
}
trap cleanup EXIT
trap 'exit 0' TERM INT HUP

printf '%s\n' \
  "dummynet in proto { tcp, udp } from any to any pipe $down_pipe" \
  "dummynet out proto { tcp, udp } from any to any pipe $up_pipe" > "$anchorconf"

if "$dnctl" pipe "$down_pipe" config bw "${down}Kbit/s"; then
  down_created=1
else
  echo "trafficcontrol: download pipe setup failed; no PF rules were loaded" >&2
  exit 1
fi
if "$dnctl" pipe "$up_pipe" config bw "${up}Kbit/s"; then
  up_created=1
else
  echo "trafficcontrol: upload pipe setup failed; no PF rules were loaded" >&2
  exit 1
fi
anchor_touched=1
"$pfctl" -a "$anchor" -f "$anchorconf"
printf 'ready\n' > "$readyfile"
chmod 644 "$readyfile"

# The watchdog handles both app death and helper SIGKILL. If the helper is
# still alive, wake its FIFO reader and let its trap own cleanup. If the
# helper itself was killed, the surviving watchdog owns the same cleanup.
helper_pid=$$
(
  while app_alive && kill -0 "$helper_pid" 2>/dev/null; do
    sleep 0.25
  done
  if kill -0 "$helper_pid" 2>/dev/null; then
    printf 'EXIT\n' > "$fifo"
  else
    cleanup
  fi
) &
watchdog=$!
printf '%s\n' "$watchdog" > "$dir/watchdog"

exec 3<>"$fifo"
while app_alive; do
  IFS= read -r line <&3 || continue
  case "$line" in
    EXIT) break ;;
    DOWN\ *)
      value=${line#DOWN }
      if valid_speed "$value"; then
        "$dnctl" pipe "$down_pipe" config bw "${value}Kbit/s"
      fi
      ;;
    UP\ *)
      value=${line#UP }
      if valid_speed "$value"; then
        "$dnctl" pipe "$up_pipe" config bw "${value}Kbit/s"
      fi
      ;;
  esac
done
exit 0
