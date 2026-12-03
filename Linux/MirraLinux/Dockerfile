# Ubuntu 24.04 + Swift + Gtk4/Adwaita + ffmpeg: the Linux app's build and test environment.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl ca-certificates gnupg git make pkg-config \
    libgtk-4-dev libadwaita-1-dev libgtk-4-bin \
    libsecret-1-dev libxml2-dev \
    ffmpeg adb \
    libcurl4-openssl-dev \
    binutils libc6-dev libstdc++-12-dev libgcc-12-dev zlib1g-dev \
    libncurses6 libedit2 libsqlite3-0 libicu74 libxml2 libz3-4 \
    && rm -rf /var/lib/apt/lists/*

# Official Swift toolchain (arm64 or x86_64 depending on the build platform).
ARG SWIFT_VERSION=6.1.2
SHELL ["/bin/bash", "-c"]
RUN set -euxo pipefail; \
    arch="$(uname -m)"; \
    if [ "$arch" = "aarch64" ]; then suffix="-aarch64"; dotsuffix="-aarch64"; else suffix=""; dotsuffix=""; fi; \
    url="https://download.swift.org/swift-${SWIFT_VERSION}-release/ubuntu2404${suffix}/swift-${SWIFT_VERSION}-RELEASE/swift-${SWIFT_VERSION}-RELEASE-ubuntu24.04${dotsuffix}.tar.gz"; \
    echo "Fetching $url"; \
    curl -fSL --retry 3 "$url" -o /tmp/swift.tar.gz; \
    tar -xzf /tmp/swift.tar.gz -C /usr/local --strip-components=1; \
    rm /tmp/swift.tar.gz; /usr/local/usr/bin/swift --version

# Toolchain lands in /usr/local/usr; expose it and the Swift PM bin on PATH.
ENV PATH="/usr/local/usr/bin:${PATH}"

WORKDIR /workspace
