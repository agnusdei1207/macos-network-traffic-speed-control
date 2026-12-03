# macOS Network Traffic Speed Control

macOS 내장 `pf`와 `dnctl`을 이용해 개발 중 네트워크 대역폭을 제한하는 앱입니다.

> **주의:** v1.1.0은 사용하지 마세요. 안전하지 않은 전역 PF ruleset 교체 방식이 포함된 이전 빌드입니다. 최신 권장 버전은 v1.1.3입니다.

## 기능

- 다운로드/업로드 100 Kbps ~ 10 Gbps
- 최대 속도 선택·직접 입력, 값과 Split 모드 저장
- 슬라이더, 입력, 프리셋, 실행 중 변경
- 앱 종료나 강제 종료 시 헬퍼 감시 프로세스가 제한을 해제
- 확인 후 앱·상태·환경설정을 정리하는 삭제 버튼

## 중요한 안전 조건

이 앱은 기본 설정을 자동으로 바꾸지 않습니다. 다음 조건을 만족하지 않으면 제한을 시작하지 않고 실패 처리합니다.

- PF가 이미 활성화되어 있어야 합니다. 앱은 PF를 켜거나 끄지 않습니다.
- 현재 활성 PF ruleset에 아래 전용 dummynet anchor가 이미 등록되어 있어야 합니다.

```pf
dummynet-anchor "com.agnusdei.trafficcontrol"
```

앱은 `/etc/pf.conf`와 메인 PF ruleset을 수정하거나 다시 로드하지 않습니다. 이 anchor를 추가·활성화하는 것은 시스템 방화벽 변경이므로 앱이 자동으로 하지 않습니다. 시스템 관리자가 설정 파일을 백업하고 영향 범위를 이해한 뒤 별도로 구성해야 합니다. 해당 조건이 없으면 앱은 작동하지 않는 것이 정상이며, 안전 검사를 우회하지 마세요.

앱은 시작 시 충돌하지 않는 동적 dummynet pipe 번호를 확인하고, 자기 anchor에만 규칙을 넣습니다. 종료 시 자기 anchor와 성공적으로 할당한 pipe만 정리합니다. 다른 앱과 동시에 pipe를 생성하는 극히 짧은 경쟁 조건은 커널에 pipe 예약 API가 없어 완전히 배제할 수 없습니다. 이 경합 중 설정 명령이 실패해 소유를 확인할 수 없는 pipe는 다른 도구의 자원일 수 있어 삭제하지 않습니다. 이 경우 anchor는 로드되지 않았으므로 트래픽은 제한되지 않으며, pipe만 재부팅 전까지 남을 수 있습니다. 다른 네트워크 셰이퍼를 켠 상태에서는 사용하지 않는 것을 권장합니다. localhost 트래픽도 제한 대상입니다.

v1.1.0 등 이전 버전의 limiter가 켜져 있는 상태에서 교체하지 마세요. 새 버전은 구버전의 전역 상태 파일을 감지하면 자동 복구를 거부합니다. 과거 런타임 ruleset을 덮어써 다른 방화벽 변경을 잃지 않기 위한 보호입니다. 이런 상태가 감지되면 현재 시스템 관리자에게 PF 상태 확인을 요청하세요.

## 설치

1. [Releases](https://github.com/agnusdei1207/macos-network-traffic-speed-control/releases)에서 최신 `TrafficControl.zip`을 받습니다.
2. 압축을 풀고 앱을 Applications로 옮깁니다.
3. 서명되지 않은 앱이므로 첫 실행은 앱을 우클릭해 **열기**를 선택합니다.
4. limiter를 켜면 관리자 암호를 요청합니다. PF가 비활성화되었거나 anchor가 없으면 시스템 설정은 변경하지 않고 오류를 표시합니다.

## 강제 종료와 복구

앱이 정상 종료되거나 `kill -9` 등으로 강제 종료되면 별도 watchdog이 앱 프로세스 종료를 감지해 전용 anchor와 pipe를 제거합니다. watchdog과 helper가 모두 강제 종료되거나 정리 명령 자체가 실패하면 시스템 상태를 임의로 지우지 않고 잔여 상태를 남깁니다. 다음 실행에 표시되는 **이전 제한 정리…** 버튼을 눌러 명시적으로 복구하세요. 전원 차단·재부팅 뒤에는 런타임 PF 규칙과 dummynet pipe는 유지되지 않습니다.

정리 명령 실패 시 앱은 성공으로 표시하지 않습니다. 상태 파일을 남겨 재시도할 수 있게 합니다. 임의로 `/etc/pf.conf`를 다시 로드하거나 전체 dummynet pipe를 비우지 않습니다.

## 삭제

앱 하단 **삭제…** 버튼을 누르고 확인하면:

- helper 종료 및 앱 전용 PF anchor 정리
- 앱 전용 pipe와 상태 디렉터리 정리
- 이 앱의 환경설정 제거
- 앱 번들을 휴지통으로 이동

다른 번들 ID의 앱은 삭제 대상 경로로 지정해도 이동하지 않습니다. 앱을 이미 Applications에서 옮겼다면 현재 번들 안의 정리 스크립트를 실행합니다.

```bash
bash "/Applications/TrafficControl.app/Contents/Resources/uninstall.sh"
```

## 빌드와 테스트

macOS GUI는 네이티브 Swift 빌드가 필요합니다. 빌드 스크립트는 Apple Silicon과 Intel을 포함하는 Universal binary를 생성합니다. Docker는 코어 테스트와 실제 `pfctl`/`dnctl` 대신 mock을 사용하는 helper lifecycle 테스트를 실행합니다. 테스트 컨테이너는 호스트 방화벽이나 네트워크 설정을 변경하지 않습니다.

```bash
./build.sh
```

테스트만 실행:

```bash
docker build -f Dockerfile -t ntsc-core-check .
docker build -f Tests/helper/Dockerfile.helper -t tc-helper-test .
docker run --rm tc-helper-test
docker image rm ntsc-core-check tc-helper-test
```

테스트 하네스는 정상 시작·속도 갱신·입력 거부·pipe 충돌·심볼릭 링크 방어·종료·앱/helper 강제 종료·stale cleanup·삭제 대상 검증을 확인합니다. mock 테스트는 실제 macOS 커널/PF 동작이나 관리자 인증 대화상자를 증명하지 않습니다.

## 알려진 한계

- 실제 macOS 관리자 인증, PF/dummynet 커널 동작, 서명·Gatekeeper는 Docker에서 검증할 수 없습니다.
- `/etc/pf.conf`에 전용 anchor를 관리자가 별도로 등록해야 합니다. 앱은 시스템 방화벽 설정을 자동 수정하지 않습니다.
- 타 프로세스가 같은 순간에 같은 동적 pipe 번호를 할당하는 경합은 mock 테스트로 재현할 수 없으며, macOS dummynet에 원자적 예약 API가 없습니다.

## 라이선스

MIT
