# 프로젝트 인텐트

## 목적

개발 중 느린 네트워크를 재현하기 위해 macOS의 `dnctl`/`pfctl` 대역폭 제한을 간단한 GUI로 켜고 끄고, 실행 중 속도를 즉시 바꾸는 도구.

## 수용 기준

1. 다운로드/업로드 100 ~ 1,000,000 Kbps를 슬라이더·입력·프리셋으로 설정할 수 있다.
2. 토글 한 번으로 제한을 켜고 끌 수 있고, 관리자 암호는 최초 1회만 요청한다.
3. 입력한 Kbps 값이 반올림 없이 `dnctl`에 전달된다.
4. 사용자 writable 파일을 `eval`하지 않으며, 명령은 검증된 프로토콜만 허용한다.
5. 앱 종료·비정상 종료 시에도 root 헬퍼와 pf 규칙이 남지 않는다.
6. 핵심 로직은 SwiftUI 없이 빌드되어 도커(Linux)에서 테스트된다.

## 제약·결정

- 서명하지 않은 앱이므로 첫 실행은 Gatekeeper 예외 처리가 필요하다.
- pf 규칙은 시스템 전역이며, 종료 시 `/etc/pf.conf`로 복원한다.
- GUI는 macOS에서만 빌드된다. 도커는 코어 모듈 빌드·테스트에만 쓴다(리눅스 컨테이너는 SwiftUI 미지원).
- 상태 저장 파일은 `/private/var/run/trafficcontrol` 아래에 두어 재부팅 시 정리된다.

## 구조 지도

- `Sources/SpeedControlCore`: 순수 값·프로토콜. UI/프로세스 의존 없음.
- `Sources/TrafficControl`: 앱, UI, 권한 헬퍼 배선. 코어에만 의존.
- `Tests/SpeedControlCoreTests`: 코어 동작 회귀 테스트.
- `scripts/package.sh`: 앱 번들·zip 생성(로컬/CI 공유).

## AI 판정

- 기준선: 기존 코드는 Swift 6.4에서 컴파일 실패(`ContentView`의 `@State` 대입).
- 리팩터 후: 도커 코어 테스트 통과, macOS `swift test` 통과, 릴리스 빌드 및 번들 생성 확인.
- 미검증: 실제 관리자 암호 프롬프트와 `dnctl`/`pfctl` 규칙 적용은 UI가 있는 macOS 환경에서 확인 필요.
