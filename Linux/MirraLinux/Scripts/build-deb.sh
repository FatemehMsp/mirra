#!/bin/bash
# Builds MirraLinux inside the builder docker image and packages a .deb.
# Usage: ./Scripts/build-deb.sh [--keep-image]
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE="${MIRRA_BUILDER_IMAGE:-mirra-linux-builder}"
VERSION="${MIRRA_VERSION:-0.9.0}"
ARCH_DEB="arm64"          # debian arch name, rewritten below for x86_64 hosts

# Ensure the builder image exists (built from the repo's Dockerfile).
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "Building the builder image (first run only)..."
    docker build --platform "$(docker version -f '{{.Server.Arch}}' | sed 's/x86_64/linux\/amd64/;s/arm64/linux\/arm64/' )" -t "$IMAGE" .
fi

CONTAINER="mirra-build-$$"
docker run -d --name "$CONTAINER" -v "$(cd ../.. && pwd)":/workspace "$IMAGE" sleep infinity >/dev/null
trap 'docker rm -f "$CONTAINER" >/dev/null 2>&1 || true' EXIT

# Copy sources into the container filesystem (bind-mount builds are much slower).
docker exec "$CONTAINER" bash -c 'mkdir -p /build && cp -r /workspace/AndroidMonitor /workspace/Linux /build/'

# Stamp the version into the binary and link the Swift runtime statically
# (otherwise the binary needs libswiftCore.so from a Swift toolchain at runtime).
docker exec -e MIRRA_BUILD_VERSION="$VERSION" "$CONTAINER" bash -c '
    cd /build/Linux/MirraLinux && swift build -c release --static-swift-stdlib 2>&1 | tail -2'

# Package the .deb (control file + binary + adb dependency note).
docker exec -e VERSION="$VERSION" "$CONTAINER" bash -c '
    set -e
    machine=$(uname -m)
    if [ "$machine" = "x86_64" ]; then debarch=amd64; else debarch=arm64; fi
    root=/tmp/mirra-deb
    rm -rf "$root"
    install -d "$root/DEBIAN" "$root/opt/mirra/bin" "$root/usr/bin" "$root/usr/share/applications" "$root/usr/share/icons/hicolor/512x512/apps" "$root/usr/share/doc/mirra"
    install -m 755 /build/Linux/MirraLinux/.build/aarch64-unknown-linux-gnu/release/MirraLinux "$root/opt/mirra/bin/mirra" 2>/dev/null \
        || install -m 755 /build/Linux/MirraLinux/.build/x86_64-unknown-linux-gnu/release/MirraLinux "$root/opt/mirra/bin/mirra"
    ln -s /opt/mirra/bin/mirra "$root/usr/bin/mirra"
    cat > "$root/DEBIAN/control" <<CTRL
Package: mirra
Version: $VERSION
Section: utils
Priority: optional
Architecture: $debarch
Depends: adb, ffmpeg, libgtk-4-1, libadwaita-1-0, libcurl4
Maintainer: Fatemeh Movasaghpour <fatemeh@mirra.app>
Description: Mirror, debug and manage Android phones from your Linux desktop
 Mirra mirrors and controls Android phones over USB or Wi-Fi: live screen,
 touch input, logcat with package filters, app management, files, quick
 device settings, packaged bug reports and crash-triggered video recording.
 The same engine as the macOS app, as a native GTK4 desktop app.
CTRL
    cat > "$root/usr/share/applications/mirra.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Mirra
Comment=Your phone, on your Linux desktop
Exec=/opt/mirra/bin/mirra
Icon=mirra
Terminal=false
Categories=Development;Utility;
DESKTOP
    cp /build/AndroidMonitor/README.md "$root/usr/share/doc/mirra/" 2>/dev/null || true
    dpkg-deb --build --root-owner-group "$root" "/tmp/mirra_${VERSION}_${debarch}.deb"
    mkdir -p /workspace/Linux/MirraLinux/dist
    cp "/tmp/mirra_${VERSION}_${debarch}.deb" /workspace/Linux/MirraLinux/dist/
    echo "=== built: /workspace/Linux/MirraLinux/dist/mirra_${VERSION}_${debarch}.deb"
'

echo "Done."
