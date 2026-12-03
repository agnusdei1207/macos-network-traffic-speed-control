#!/bin/bash
set -euo pipefail

ROOT=$(mktemp -d)
trap 'cleanup_all; rm -rf "$ROOT"' EXIT

cleanup_all() {
  for pid in $(jobs -pr); do kill -KILL "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
}

PASS=0
FAIL=0
scenario() {
  local name=$1
  shift
  if "$@"; then
    echo "PASS $name"
    PASS=$((PASS + 1))
  else
    echo "FAIL $name"
    FAIL=$((FAIL + 1))
  fi
}

new_env() {
  CASE_ROOT="$ROOT/$RANDOM-$RANDOM"
  mkdir -p "$CASE_ROOT"
  : > "$CASE_ROOT/log"
  : > "$CASE_ROOT/pipes"
  : > "$CASE_ROOT/live-anchor-hook"
  echo 'dummynet-anchor "com.agnusdei.trafficcontrol" all' > "$CASE_ROOT/live-anchor-hook"
  touch "$CASE_ROOT/pf-enabled"
  export STUB_ROOT="$CASE_ROOT"
  export TC_TEST=1
  export TC_DIR="$CASE_ROOT/state"
  export TC_PFCTL="/work/Tests/helper/stubs/pfctl"
  export TC_DNCTL="/work/Tests/helper/stubs/dnctl"
  export TC_PF_CONFIG="$CASE_ROOT/pf.conf"
  unset TC_TEST_PIPE_BASE || true
  unset STUB_FAIL_CONFIG_PIPE || true
  echo 'unchanged original config' > "$TC_PF_CONFIG"
}

start_pair() {
  local app_pid helper_pid
  sleep 60 &
  app_pid=$!
  /bin/sh -s -- 1000 "$app_pid" 1000 2000 </work/scripts/helper.sh >"$CASE_ROOT/helper.out" 2>"$CASE_ROOT/helper.err" &
  helper_pid=$!
  for _ in {1..100}; do
    [ -f "$TC_DIR/ready" ] && break
    if ! kill -0 "$helper_pid" 2>/dev/null; then
      cat "$CASE_ROOT/helper.err" >&2
      return 1
    fi
    sleep 0.05
  done
  [ -f "$TC_DIR/ready" ] || return 1
  APP_PID=$app_pid
  HELPER_PID=$helper_pid
}

stop_pair() {
  local app_pid=$1 helper_pid=$2
  [ -p "$TC_DIR/cmd" ] && printf 'EXIT\n' > "$TC_DIR/cmd" || true
  wait "$helper_pid" 2>/dev/null || true
  kill "$app_pid" 2>/dev/null || true
  wait "$app_pid" 2>/dev/null || true
}

check() {
  [ "$1" = "$2" ]
}

scenario_a_startup() {
  new_env
  start_pair
  app=$APP_PID hp=$HELPER_PID
  read -r down up < "$TC_DIR/pipe_ids"
  local ok=0
  [ -d "$TC_DIR" ] && [ -p "$TC_DIR/cmd" ] && [ -f "$TC_DIR/ready" ] &&
    grep -q 'pfctl -s info' "$CASE_ROOT/log" &&
    ! grep -Eq 'pfctl -e|pfctl -d' "$CASE_ROOT/log" &&
    grep -q "^$down: 1000Kbit/s$" "$CASE_ROOT/pipes" &&
    grep -q "^$up: 2000Kbit/s$" "$CASE_ROOT/pipes" && ok=1
  stop_pair "$app" "$hp"
  [ "$ok" -eq 1 ] && [ ! -e "$TC_DIR" ]
}

scenario_b_commands() {
  new_env
  start_pair
  app=$APP_PID hp=$HELPER_PID
  read -r down up < "$TC_DIR/pipe_ids"
  printf 'DOWN 4096\nUP 8192\nDOWN 99999999\nDOWN 123;touch %s/pwned\n' "$CASE_ROOT" > "$TC_DIR/cmd"
  sleep 0.15
  local ok=0
  grep -q "^$down: 4096Kbit/s$" "$CASE_ROOT/pipes" &&
    grep -q "^$up: 8192Kbit/s$" "$CASE_ROOT/pipes" &&
    [ "$(grep -c ' config bw ' "$CASE_ROOT/log")" -eq 4 ] &&
    [ ! -e "$CASE_ROOT/pwned" ] && ok=1
  stop_pair "$app" "$hp"
  [ "$ok" -eq 1 ]
}

scenario_c_cleanup() {
  new_env
  printf '77: 77Kbit/s\n' > "$CASE_ROOT/pipes"
  start_pair
  app=$APP_PID hp=$HELPER_PID
  stop_pair "$app" "$hp"
  [ ! -e "$TC_DIR" ] &&
    [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    grep -q '^77: 77Kbit/s$' "$CASE_ROOT/pipes" &&
    [ "$(wc -l < "$CASE_ROOT/pipes")" -eq 1 ] &&
    ! grep -q 'pfctl -d' "$CASE_ROOT/log" &&
    ! grep -q 'pfctl -f /etc/pf.conf' "$CASE_ROOT/log" &&
    cmp -s "$TC_PF_CONFIG" <(printf 'unchanged original config\n')
}

scenario_d_app_term() {
  new_env
  start_pair
  app=$APP_PID hp=$HELPER_PID
  kill -TERM "$app"
  wait "$app" 2>/dev/null || true
  for _ in {1..60}; do [ ! -e "$TC_DIR" ] && break; sleep 0.05; done
  wait "$hp" 2>/dev/null || true
  [ ! -e "$TC_DIR" ] && [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    ! grep -Eq '^3100[12]:' "$CASE_ROOT/pipes"
}

scenario_e_invalid_args() {
  new_env
  for args in 'abc 12 100 200' '100 abc 100 200' '100 12 x 200' '100 12 99 200' '100 12 100 10000001'; do
    set +e
    /bin/sh -s -- $args </work/scripts/helper.sh >/dev/null 2>&1
    result=$?
    set -e
    [ "$result" -eq 2 ] || return 1
  done
  ! grep -q '^dnctl pipe .* config' "$CASE_ROOT/log" &&
    ! grep -q ' -f ' "$CASE_ROOT/log"
}

scenario_f_collision() {
  new_env
  export TC_TEST_PIPE_BASE=31001
  echo '31001: 55Mbit/s' > "$CASE_ROOT/pipes"
  sleep 60 &
  local app=$!
  set +e
  /bin/sh -s -- 1000 "$app" 1000 2000 </work/scripts/helper.sh >/dev/null 2>&1
  local result=$?
  set -e
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ "$result" -eq 3 ] &&
    grep -q '^31001: 55Mbit/s$' "$CASE_ROOT/pipes" &&
    ! grep -q '^dnctl pipe .* config' "$CASE_ROOT/log" &&
    [ ! -e "$TC_DIR" ]
}

scenario_g_symlink() {
  new_env
  mkdir "$CASE_ROOT/target"
  ln -s "$CASE_ROOT/target" "$TC_DIR"
  sleep 60 &
  local app=$!
  set +e
  /bin/sh -s -- 1000 "$app" 1000 2000 </work/scripts/helper.sh >/dev/null 2>&1
  local result=$?
  set -e
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ "$result" -eq 4 ] && [ -L "$TC_DIR" ] &&
    [ -z "$(cat "$CASE_ROOT/log")" ]
}

scenario_h_stale_after_helper_and_watchdog_kill() {
  new_env
  start_pair
  app=$APP_PID hp=$HELPER_PID
  local watchdog
  watchdog=$(cat "$TC_DIR/watchdog")
  kill -KILL "$hp" "$watchdog" 2>/dev/null || true
  wait "$hp" 2>/dev/null || true
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ -d "$TC_DIR" ] && ! kill -0 "$hp" 2>/dev/null || return 1
  bash /work/scripts/uninstall.sh --yes --root-only
  [ ! -e "$TC_DIR" ] && [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    [ ! -s "$CASE_ROOT/pipes" ]
}

scenario_i_cleanup_once() {
  new_env
  touch "$CASE_ROOT/slow-cleanup"
  start_pair
  app=$APP_PID hp=$HELPER_PID
  printf 'EXIT\n' > "$TC_DIR/cmd"
  for _ in {1..30}; do
    grep -q 'pfctl -a .* -F all' "$CASE_ROOT/log" && break
    sleep 0.02
  done
  kill -TERM "$hp" 2>/dev/null || true
  wait "$hp" 2>/dev/null || true
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ "$(grep -c 'pfctl -a .* -F all' "$CASE_ROOT/log")" -eq 1 ] &&
    [ ! -e "$TC_DIR" ]
}

scenario_j_app_sigkill() {
  new_env
  start_pair
  app=$APP_PID hp=$HELPER_PID
  local start end
  start=$(date +%s%3N)
  kill -KILL "$app"
  wait "$app" 2>/dev/null || true
  for _ in {1..60}; do [ ! -e "$TC_DIR" ] && break; sleep 0.05; done
  end=$(date +%s%3N)
  wait "$hp" 2>/dev/null || true
  [ $((end - start)) -le 3000 ] &&
    [ ! -e "$TC_DIR" ] &&
    [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    [ ! -s "$CASE_ROOT/pipes" ]
}

scenario_k_helper_sigkill_watchdog_cleanup() {
  new_env
  start_pair
  local app=$APP_PID hp=$HELPER_PID
  kill -KILL "$hp"
  wait "$hp" 2>/dev/null || true
  for _ in {1..60}; do [ ! -e "$TC_DIR" ] && break; sleep 0.05; done
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ ! -e "$TC_DIR" ] &&
    [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    [ ! -s "$CASE_ROOT/pipes" ] &&
    [ "$(grep -c 'pfctl -a .* -F all' "$CASE_ROOT/log")" -eq 1 ]
}

scenario_l_pf_disabled_refuses_without_mutation() {
  new_env
  rm "$CASE_ROOT/pf-enabled"
  sleep 60 &
  local app=$!
  set +e
  /bin/sh /work/scripts/helper.sh 1000 "$app" 1000 2000 >/dev/null 2>&1
  local result=$?
  set -e
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ "$result" -eq 6 ] && [ ! -e "$TC_DIR" ] &&
    ! grep -q '^dnctl pipe .* config' "$CASE_ROOT/log"
}

scenario_m_missing_active_anchor_refuses_without_mutation() {
  new_env
  : > "$CASE_ROOT/live-anchor-hook"
  sleep 60 &
  local app=$!
  set +e
  /bin/sh /work/scripts/helper.sh 1000 "$app" 1000 2000 >/dev/null 2>&1
  local result=$?
  set -e
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ "$result" -eq 7 ] && [ ! -e "$TC_DIR" ] &&
    ! grep -q '^dnctl pipe .* config' "$CASE_ROOT/log"
}

scenario_n_uninstall_moves_only_our_app_to_trash() {
  new_env
  local app="$CASE_ROOT/Applications/TrafficControl.app"
  mkdir -p "$app/Contents"
  cat > "$app/Contents/Info.plist" <<'PLIST'
<dict>
<key>CFBundleIdentifier</key>
<string>com.agnusdei1207.trafficcontrol</string>
</dict>
PLIST
  export HOME="$CASE_ROOT/home"
  bash /work/scripts/uninstall.sh --yes --app "$app" >/dev/null
  [ ! -e "$app" ] && [ -d "$HOME/.Trash/TrafficControl.app" ]
}

scenario_o_uninstall_rejects_other_bundle() {
  new_env
  local app="$CASE_ROOT/Applications/Other.app"
  mkdir -p "$app/Contents"
  cat > "$app/Contents/Info.plist" <<'PLIST'
<dict>
<key>CFBundleIdentifier</key>
<string>com.example.other</string>
</dict>
PLIST
  export HOME="$CASE_ROOT/home"
  set +e
  bash /work/scripts/uninstall.sh --yes --app "$app" >/dev/null 2>&1
  local result=$?
  set -e
  [ "$result" -ne 0 ] && [ -d "$app" ] && [ ! -e "$HOME/.Trash/Other.app" ]
}

scenario_p_cleanup_failure_stays_visible_and_retries() {
  new_env
  touch "$CASE_ROOT/fail-flush"
  start_pair
  local app=$APP_PID hp=$HELPER_PID
  printf 'EXIT\n' > "$TC_DIR/cmd"
  wait "$hp" 2>/dev/null || true
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ -f "$TC_DIR/cleanup_failed" ] &&
    [ -s "$CASE_ROOT/anchor-rules" ] &&
    grep -q '^cleanup failed$' "$TC_DIR/cleanup_failed" || return 1
  rm "$CASE_ROOT/fail-flush"
  bash /work/scripts/uninstall.sh --yes --root-only
  [ ! -e "$TC_DIR" ] && [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    [ ! -s "$CASE_ROOT/pipes" ]
}

scenario_q_pid_reuse_mismatch_is_not_signalled() {
  new_env
  mkdir "$TC_DIR"
  printf '%s 999999 1000 1000 2000\n' "$$" > "$TC_DIR/pid"
  set +e
  bash /work/scripts/uninstall.sh --yes --root-only >/dev/null 2>&1
  local result=$?
  set -e
  [ "$result" -eq 5 ] &&
    [ -f "$TC_DIR/pid" ] &&
    ! grep -q 'pfctl -a .* -F all' "$CASE_ROOT/log" &&
    kill -0 "$$" 2>/dev/null
}

scenario_r_legacy_global_state_fails_closed() {
  new_env
  mkdir "$TC_DIR"
  echo 'legacy global pf snapshot' > "$TC_DIR/pf.conf"
  set +e
  bash /work/scripts/uninstall.sh --yes --root-only >/dev/null 2>&1
  local result=$?
  set -e
  [ "$result" -eq 12 ] &&
    [ -f "$TC_DIR/pf.conf" ] &&
    [ -z "$(cat "$CASE_ROOT/log")" ]
}

scenario_s_partial_pipe_setup_never_deletes_unowned_pipe() {
  new_env
  export TC_TEST_PIPE_BASE=31001
  export STUB_FAIL_CONFIG_PIPE=31002
  sleep 60 &
  local app=$!
  set +e
  /bin/sh -s -- 1000 "$app" 1000 2000 </work/scripts/helper.sh >/dev/null 2>&1
  local result=$?
  set -e
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ "$result" -ne 0 ] &&
    grep -q '^31002: external allocation$' "$CASE_ROOT/pipes" &&
    ! grep -q '^31001:' "$CASE_ROOT/pipes" &&
    [ ! -s "$CASE_ROOT/anchor-rules" ] &&
    [ ! -e "$TC_DIR" ]
}

scenario A_startup scenario_a_startup
scenario B_commands scenario_b_commands
scenario C_cleanup scenario_c_cleanup
scenario D_app_term scenario_d_app_term
scenario E_invalid_args scenario_e_invalid_args
scenario F_pipe_collision scenario_f_collision
scenario G_symlink_defense scenario_g_symlink
scenario H_kill_both_and_manual_stale_cleanup scenario_h_stale_after_helper_and_watchdog_kill
scenario I_cleanup_is_idempotent scenario_i_cleanup_once
scenario J_app_SIGKILL_restores_unlimited scenario_j_app_sigkill
scenario K_helper_SIGKILL_watchdog_cleanup scenario_k_helper_sigkill_watchdog_cleanup
scenario L_PF_disabled_fails_closed scenario_l_pf_disabled_refuses_without_mutation
scenario M_missing_anchor_fails_closed scenario_m_missing_active_anchor_refuses_without_mutation
scenario N_uninstall_moves_our_bundle scenario_n_uninstall_moves_only_our_app_to_trash
scenario O_uninstall_refuses_foreign_bundle scenario_o_uninstall_rejects_other_bundle
scenario P_cleanup_failure_is_visible_and_retryable scenario_p_cleanup_failure_stays_visible_and_retries
scenario Q_pid_reuse_mismatch_fails_closed scenario_q_pid_reuse_mismatch_is_not_signalled
scenario R_legacy_global_state_fails_closed scenario_r_legacy_global_state_fails_closed
scenario S_partial_setup_never_deletes_unowned_pipe scenario_s_partial_pipe_setup_never_deletes_unowned_pipe

echo "RESULT pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
