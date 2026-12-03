# 저장소 운영 계약

- 게이트: `./build.sh` (도커 코어 테스트 → Docker helper lifecycle 시나리오 → 네이티브 릴리스 빌드 → 번들). 모든 변경은 이 게이트 통과 후 커밋·푸시한다.
- 빠른 로컬 검증: `docker build -f Dockerfile -t ntsc-core-check .`, `docker build -f Tests/helper/Dockerfile.helper -t tc-helper-test . && docker run --rm tc-helper-test`. XCTest는 전체 Xcode가 필요하고, 없으면 도커 테스트로 대체한다.
- 커밋: 소문자 영문 동사 시작, 변경 이유를 한 줄로 (예: `fix: keep exact bandwidth value`).
- 보호 구간: `Sources/SpeedControlCore`의 명령 프로토콜과 `scripts/helper.sh`의 root cleanup 경계는 안전 계약이다. 변경 시 해당 Docker 테스트를 먼저 갱신한다.
- 비밀: 토큰·인증정보는 저장소에 넣지 않는다. 릴리스는 CI의 `GITHUB_TOKEN`을 쓴다.
- 인텐트·용어: `docs/INTENT.md`, `docs/GLOSSARY.md`. 구조는 `docs/INTENT.md`의 구조 지도를 따른다.
- 도커 자원: 태스크 소유 이미지/컨테이너는 같은 변경에서 회수하고, 광역 prune은 쓰지 않는다.
