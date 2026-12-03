# 프로젝트 인텐트

## 목적

개발 중 느린 네트워크를 재현하기 위해 macOS의 `dnctl`/`pfctl` 대역폭 제한을 간단한 GUI로 켜고 끄고, 실행 중 속도를 즉시 바꾸는 도구.

## 수용 기준

1. 다운로드/업로드 100 ~ 10,000,000 Kbps(절대 상한 10 Gbps)를 슬라이더·입력·프리셋으로 설정할 수 있다. 최대 속도 설정은 1M/10M/100M/1G(기본)/10G와 직접 입력을 지원하고 다음 실행에도 유지된다.
2. 토글 한 번으로 제한을 켜고 끌 수 있고, 관리자 암호는 최초 1회만 요청한다.
3. 입력한 Kbps 값이 반올림 없이 `dnctl`에 전달된다.
4. 사용자 writable 파일을 `eval`하지 않으며, 명령은 검증된 프로토콜만 허용한다. 헬퍼 인자는 `uid appPID down up`이며 생존 판정은 `appPID`로, 소유권은 `uid`로만 쓴다.
5. **완전 삭제(확인 후)**: 앱의 "삭제…" 버튼 또는 번들 `uninstall.sh`가 헬퍼 종료, anchor 규칙 제거, 파이프 1·2 삭제, 상태 디렉터리 삭제, 앱 휴지통 이동을 수행한다. 취소·실패 시 아무것도 바꾸지 않는다.
6. **pf 원상복구 / 원본 미변경**: `/etc/pf.conf`는 읽기만 하고, 메인 규칙을 복사해 만든 임시본에 우리 anchor 두 줄만 붙여 로드한다. 시작 전 pf 활성 여부를 기록해 원래 꺼져 있었으면 종료 시 `pfctl -d`로 되돌리고, 원래 켜져 있었으면 켜둔다. cleanup은 EXIT·TERM·INT·HUP에서 가드로 한 번만 실행된다.
7. 헬퍼 종료 후 FIFO·pid·임시본·상태 디렉터리가 남지 않는다. 일반 파일에 EXIT를 쓰지 않고, 실제 FIFO이고 헬퍼가 살아 있을 때만 쓴다.
8. 핵심 로직은 SwiftUI 없이 빌드되어 도커(Linux)에서 테스트된다.

## 제약·결정

- 서명하지 않은 앱이므로 첫 실행은 Gatekeeper 예외 처리가 필요하다.
- pf 규칙은 시스템 전역이며, 원본 대신 임시본 + anchor로 격리한다. 다른 dummynet 파이프와 `/etc/pf.conf`는 건드리지 않는다.
- 상태 디렉터리는 root 소유 `/private/var/run/trafficcontrol` 아래에 두어 재부팅 시 정리된다. 앱이 FIFO를 쓸 수 있도록 search 비트(711)만 열어 둔다.
- GUI는 macOS에서만 빌드된다. 도커는 코어 모듈 빌드·테스트에만 쓴다(리눅스 컨테이너는 SwiftUI 미지원).
- 헬퍼 본문은 `TrafficLimiter.swift`의 문자열 한 곳에만 있다. `scripts/`에 중복 본문을 두지 않는다.
- 삭제 스크립트는 `scripts/uninstall.sh`가 단일 정본이고 패키징 시 번들 리소스로 복사된다.

## 구조 지도

- `Sources/SpeedControlCore`: 순수 값·프로토콜. UI/프로세스 의존 없음.
- `Sources/TrafficControl`: 앱, UI, 테마, 권한 헬퍼 배선. 코어에만 의존.
- `Tests/SpeedControlCoreTests`: 코어 동작 회귀 테스트.
- `scripts/package.sh`: 앱 번들·zip 생성(로컬/CI 공유). uninstall.sh 함께 번들.
- `scripts/uninstall.sh`: 완전 삭제 단일 정본.

## AI 판정 (2026-12-04)

검증함:

- 도커에서 `swift test -c release` 통과(코어 테스트 10건, 실패 0).
- 헬퍼 본문 추출 후 `sh -n` 통과, `bash -n scripts/uninstall.sh scripts/package.sh build.sh` 통과.
- `./build.sh` 전체 성공, `TrafficControl.zip` 생성 및 `unzip -l`로 `Contents/Resources/uninstall.sh` 포함 확인.
- `grep`으로 `dnctl -q flush`, `pfctl -f -`, `/etc/pf.conf` 쓰기 없음 확인.
- macOS 네이티브 `swift build -c release` 성공 여부는 로컬 빌드 출력으로 확인.

미검증(환경 제약):

- 실제 관리자 암호 프롬프트, `pfctl`/`dnctl` 규칙 적용·복원, FIFO 쓰기와 헬퍼 생존 판정은 root가 필요한 비대화식 환경에서 실행하지 않았다.
- 임시본 방식의 한계: 시작 시점 이후에 다른 프로세스가 추가한 런타임 pf 규칙은 종료 시 `/etc/pf.conf` 복원 과정에서 사라질 수 있다.
- macOS runner의 CI 릴리스 생성은 원격 Actions 상태로만 확인한다(로컬에서 재현 불가).
