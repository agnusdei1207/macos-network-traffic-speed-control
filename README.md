# macOS Network Traffic Speed Control

개발 중 느린 네트워크를 재현하는 macOS용 대역폭 제한 앱입니다. macOS 내장 `dnctl`(dummynet)과 `pfctl`을 사용합니다.

## 기능

- 다운로드/업로드 100 Kbps ~ 1 Gbps 제한
- 슬라이더, 직접 입력, 프리셋(512K ~ 1G)
- Up/Down 분리 모드
- 실행 중 속도 즉시 변경 ( 암호 재입력 없음)
- 관리자 암호는 최초 활성화 시 1회만 요청

## 설치

1. [Releases](https://github.com/agnusdei1207/macos-network-traffic-speed-control/releases)에서 `TrafficControl.zip` 다운로드
2. 압축 해제 후 `TrafficControl.app`을 Applications로 이동
3. 첫 실행은 우클릭 → 열기 (서명되지 않은 앱이므로 Gatekeeper 경고가 나옵니다)
4. 토글을 켜면 관리자 암호를 요청합니다

종료 시 dummynet 파이프를 비우고 `/etc/pf.conf`로 pf 규칙을 복원합니다.

## 요구 사항

- macOS 13 이상
- 관리자 권한 (시스템 네트워크 도구 사용)

## 빌드

도커가 순수 로직 모듈의 빌드·테스트를 맡고, macOS에서 GUI 앱을 빌드합니다.

```bash
./build.sh
```

생성물: `TrafficControl.zip`, `TrafficControl.app`

빠른 검증만:

```bash
swift test                                   # macOS
docker build -f Dockerfile -t ntsc-core-check .        # Linux (코어 테스트)
```

## 구조

- `Sources/SpeedControlCore` — 값 검증과 명령 프로토콜. SwiftUI 의존 없음.
- `Sources/TrafficControl` — UI와 권한 헬퍼 배선.
- `docs/INTENT.md`, `docs/GLOSSARY.md` — 목적·결정·용어.

자세한 운영 규칙은 `AGENTS.md`를 참고하세요.

## 라이선스

MIT
