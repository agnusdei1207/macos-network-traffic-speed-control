# macOS Network Traffic Speed Control

개발 중 느린 네트워크를 재현하는 macOS용 대역폭 제한 앱입니다. macOS 내장 `dnctl`(dummynet)과 `pfctl`을 사용합니다.

## 기능

- 다운로드/업로드 100 Kbps ~ 10 Gbps 제한 (기본 상한 1 Gbps)
- 최대 속도 설정: 1 Mbps / 10 Mbps / 100 Mbps / 1 Gbps(기본) / 10 Gbps + 직접 입력(100 ~ 10,000,000 Kbps)
- 슬라이더, 직접 입력, 프리셋(상한에 맞춰 노출), Enter로 입력 확정
- Up/Down 분리 모드, 마지막 값·분리 모드·최대 속도는 다음 실행에도 유지
- 실행 중 속도 즉시 변경 (암호 재입력 없음)
- 관리자 암호는 최초 활성화 시 1회만 요청
- 앱 내 "삭제…" 버튼으로 헬퍼·pf 규칙·앱까지 한 번에 정리

## 설치

1. [Releases](https://github.com/agnusdei1207/macos-network-traffic-speed-control/releases)에서 `TrafficControl.zip` 다운로드
2. 압축 해제 후 `TrafficControl.app`을 Applications로 이동
3. 첫 실행은 우클릭 → 열기 (서명되지 않은 앱이므로 Gatekeeper 경고가 나옵니다)
4. 토글을 켜면 관리자 암호를 요청합니다

## 삭제

앱 실행 중 하단의 **삭제…** 버튼을 누르고 확인창에서 **삭제**를 선택하면 헬퍼 종료, 우리 anchor 규칙 제거, 임시 상태 파일 삭제, 앱의 휴지통 이동까지 한 번에 처리됩니다.

앱을 이미 지웠거나 터미널에서 정리하려면 번들된 같은 스크립트를 실행하세요 (패키지에 `Contents/Resources/uninstall.sh`로 포함됩니다).

```bash
bash /Applications/TrafficControl.app/Contents/Resources/uninstall.sh
```

터미널에서 이 스크립트를 직접 실행하면 진행 전에 확인을 묻습니다. 이미 승인된 셸에서 자동으로 진행하려면 `--yes`를 붙입니다. 관리자 권한은 한 번만 요청합니다.

앱 없이 수동으로 상태만 확인하려면:

```bash
/sbin/pfctl -a com.agnusdei.trafficcontrol -sr; /usr/sbin/dnctl list; ls -ld /private/var/run/trafficcontrol
```

`/etc/pf.conf`는 읽기만 하며 수정하지 않습니다. 다른 dummynet 파이프(예: Network Link Conditioner)는 지우지 않습니다.

## 요구 사항

- macOS 13 이상
- 관리자 권한 (시스템 네트워크 도구 사용)

## 빌드

도커가 순수 로직 모듈의 빌드·테스트를 맡고, macOS에서 GUI 앱을 빌드합니다.

```bash
./build.sh
```

생성물: `TrafficControl.zip`, `TrafficControl.app` (번들 안에 `Contents/Resources/uninstall.sh` 포함)

빠른 검증만:

```bash
swift test                                        # macOS
docker build -f Dockerfile -t ntsc-core-check .   # Linux (코어 테스트)
```

## 구조

- `Sources/SpeedControlCore` — 값 검증과 명령 프로토콜. SwiftUI 의존 없음.
- `Sources/TrafficControl` — UI, 테마, 권한 헬퍼 배선.
- `scripts/uninstall.sh` — 완전 삭제의 단일 정본 (번들 리소스로도 복사).
- `docs/INTENT.md`, `docs/GLOSSARY.md` — 목적·결정·용어.

자세한 운영 규칙은 `AGENTS.md`를 참고하세요.

## 라이선스

MIT
