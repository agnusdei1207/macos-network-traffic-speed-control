#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="TrafficControl"
IMAGE="ntsc-core-check-$$"

# 삭제 스크립트는 번들 정본이므로 패키징 전에 존재를 확인한다.
[ -f scripts/uninstall.sh ] || { echo "scripts/uninstall.sh가 없습니다." >&2; exit 1; }

# 이 태스크가 만든 이미지만 제거한다. 광역 prune은 쓰지 않는다.
cleanup() { docker image rm -f "$IMAGE" >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "==> [1/2] Docker: 순수 로직 빌드 + 단위 테스트"
docker build --label "owner=$IMAGE" -t "$IMAGE" -f Dockerfile .

echo "==> [2/2] macOS: 릴리스 빌드 + 앱 번들"
# 전체 Xcode가 있는 환경에서는 macOS 테스트도 함께 돌린다.
# CommandLineTools만 있으면 XCTest 모듈이 없어 도커 테스트로 대체한다.
if [ -d /Applications/Xcode.app ]; then
    swift test
else
    echo "Xcode 없음: macOS XCTest 건너뜀 (도커 테스트가 같은 코어를 검증)"
fi
swift build -c release
bash scripts/package.sh .build/release

echo "완료: $APP.zip"
