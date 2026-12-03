FROM swift:6.0

WORKDIR /work
COPY Package.core.swift Package.swift
COPY Sources/SpeedControlCore Sources/SpeedControlCore
COPY Tests/SpeedControlCoreTests Tests/SpeedControlCoreTests

RUN swift test -c release
