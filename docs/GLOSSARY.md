# 용어집

| 용어 | 의미 |
|---|---|
| Speed | 검증된 대역폭 값. 단위 Kbit/s, 범위 100 ~ 10,000,000(절대 상한). |
| Direction | 트래픽 방향. download/upload는 실행 시 충돌 없는 pipe ID를 할당한다. |
| LimiterCommand | 앱이 권한 헬퍼에 보내는 명령. `DOWN N`, `UP N`, `EXIT` 세 가지뿐이다. |
| 헬퍼 | 관리자 권한으로 `dnctl`/`pfctl`을 설정하고 FIFO 명령을 처리하는 짧은 셸 프로세스. 인자는 `uid appPID down up`. |
| FIFO | 헬퍼가 만든 명령 파이프. 소유자만 쓸 수 있다. 일반 파일이 아니어야 한다. |
| anchor | PF의 이름 붙은 규칙 공간. `com.agnusdei.trafficcontrol`만 사용하며 메인 ruleset은 건드리지 않는다. |
| 전용 pipe ID | 현재 사용 중인지 확인한 뒤 동적 할당하는 10,000~59,999 범위의 dummynet 번호. |
| watchdog | 앱과 helper 생존을 확인하고 앱 또는 helper가 비정상 종료되면 cleanup을 수행하는 helper 자식 프로세스. |
| 상태 디렉터리 | `/private/var/run/trafficcontrol`. helper PID, FIFO, ready marker, 동적 pipe ID 및 cleanup 실패 상태를 담는다. |
| 최대 속도 | 슬라이더 상한. 프리셋과 현재값을 이 값 아래로 보정한다. |
| 코어 | `SpeedControlCore` 모듈. 도커에서 테스트되는 SwiftUI 비의존 로직. |
| 완전 삭제 | 확인 후 헬퍼·anchor·파이프·상태 파일·앱까지 정리하는 동작. `scripts/uninstall.sh`가 단일 정본. |
