# 용어집

| 용어 | 의미 |
|---|---|
| Speed | 검증된 대역폭 값. 단위 Kbit/s, 범위 100 ~ 1,000,000. |
| Direction | 트래픽 방향. download(pipe 1), upload(pipe 2). |
| LimiterCommand | 앱이 권한 헬퍼에 보내는 명령. `DOWN N`, `UP N`, `EXIT` 세 가지뿐이다. |
| 헬퍼 | 관리자 권한으로 `dnctl`/`pfctl`을 설정하고 FIFO 명령을 처리하는 짧은 셸 프로세스. |
| FIFO | 헬퍼가 만든 명령 파이프. 소유자만 쓸 수 있다. |
| 코어 | `SpeedControlCore` 모듈. 도커에서 테스트되는 SwiftUI 비의존 로직. |
