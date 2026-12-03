# 프로젝트 인텐트

## 목적

개발 중 느린 네트워크를 재현하는 macOS GUI. root 권한을 사용하므로, 실패 시 전역 상태를 추측해서 복구하기보다 변경 범위를 앱 전용 PF anchor와 충돌을 확인한 dummynet pipe로 제한하고 실패를 사용자에게 알린다.

## 수용 기준

1. 다운로드/업로드 100 ~ 10,000,000 Kbps를 설정한다. 사용자 지정 최대치와 마지막 속도·Split 설정은 재실행 뒤에도 유지된다.
2. 실제 활성 PF ruleset에 앱 전용 dummynet anchor가 없거나 PF가 꺼져 있으면 시작을 거부한다. 앱은 PF를 켜거나 `/etc/pf.conf`·메인 ruleset을 수정/재로드하지 않는다.
3. 현재 존재하는 dummynet pipe ID와 충돌하면 시작을 거부한다. 성공 시 자체 anchor만 추가하고, 정리 시 그 anchor가 참조하는 자체 pipe만 제거한다.
4. 유효한 `DOWN N`, `UP N`, `EXIT` 프로토콜만 처리한다. 셸 `eval`은 사용하지 않는다.
5. 앱 정상·강제 종료 시 watchdog이 helper cleanup을 유도한다. helper/watchdog 동시 강제 종료 등 자동 복구할 수 없는 상태는 다음 앱 실행에서 표시하고, 사용자가 눌렀을 때만 관리자 정리를 시도한다.
6. cleanup 실패 시 성공으로 표시하지 않고 상태 파일을 남겨 재시도 가능하게 한다. `/etc/pf.conf`와 제3자 dummynet 설정은 변경하지 않는다.
7. 삭제는 확인 뒤 전용 anchor·검증 가능한 자체 pipe·상태·이 앱의 환경설정만 정리하고, bundle ID가 일치하는 앱만 휴지통으로 옮긴다.
8. 순수 코어 테스트와 helper lifecycle 시나리오를 실제 시스템 명령이 아닌 Docker mock에서 수행한다. 실제 macOS 커널 검증과 구분해 보고한다.

## 제약·결정

- 실제 macOS 관리자 권한, PF kernel과 dummynet은 Docker Linux에서 검증할 수 없다.
- PF가 켜져 있고 활성 root ruleset에 `dummynet-anchor "com.agnusdei.trafficcontrol"`이 등록된 환경만 지원한다. 앱은 방화벽 설정의 자동 편집을 거부한다.
- 앱은 런타임 main ruleset reload, `dnctl flush`, 시스템 파일 쓰기를 하지 않는다.
- 동적 pipe ID 선택 전 현재 사용 중 ID를 확인한다. 외부 프로세스와의 원자적 pipe 예약 API가 없어 매우 짧은 check/create 경쟁 가능성은 남으며, 이는 제거할 수 없는 제한이다.
- 앱 종료 watchdog은 앱 프로세스 종료 및 helper SIGKILL을 처리한다. watchdog까지 동시에 SIGKILL되면 자동 실행 주체가 남지 않으므로 다음 실행에서 수동 정리가 필요하다.
- helper 및 삭제 스크립트의 단일 정본은 `scripts/helper.sh`, `scripts/uninstall.sh`이다. 둘 다 번들 리소스로 포함한다.

## 구조 지도

- `Sources/SpeedControlCore`: 순수 속도 값·명령 프로토콜과 단위 테스트.
- `Sources/TrafficControl`: SwiftUI UI, 모델, 프로세스·helper 연결.
- `scripts/helper.sh`: root 권한 helper의 단일 정본.
- `scripts/uninstall.sh`: 시스템 상태와 앱 삭제의 단일 정본.
- `Tests/helper`: 실제 pfctl/dnctl을 호출하지 않는 Docker lifecycle 테스트.
- `scripts/package.sh`: macOS app bundle과 ZIP 생성.

## AI 판정 (2026-12-04)

검증함:

- Docker 코어 테스트 및 `Tests/helper` 시나리오 A–S (19건).
- 테스트는 mock PF 활성화, anchor, pipe registry를 사용하며 앱 강제 종료 후 helper cleanup 및 cleanup 실패의 stale 상태를 확인한다.
- Shell 문법 검사, macOS Universal release build(arm64+x86_64), app ZIP의 helper/uninstall 리소스 포함.
- macOS의 `pfctl -n` dry-run에서 dummynet anchor 선언과 anchor 규칙 문법 통과. `-n` 옵션으로 커널 ruleset은 변경하지 않았다.
- 정적 검토: `/etc/pf.conf` 수정, main PF ruleset reload, 전역 `dnctl flush`는 하지 않는다.

미검증:

- 실제 macOS PF grammar·anchor 평가·`pfctl` 종료 코드와 `dnctl` pipe 동작, sudo prompt, GUI 삭제·휴지통 처리, Gatekeeper.
- 타 프로세스와의 동시 pipe allocation 경합.
- helper와 watchdog을 모두 SIGKILL하거나 cleanup 명령이 커널에서 실패하는 경우에는 즉시 자동복원을 보장할 수 없다. 해당 경우 상태를 숨기지 않고 다음 실행에서 사용자 정리를 요청한다.
