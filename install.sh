#!/bin/sh
# Mirra installer (macOS and Ubuntu/Linux).
#
#   curl -fsSL https://raw.githubusercontent.com/FatemehMsp/mirra/main/install.sh | sh
#
# macOS:  downloads the latest release DMG, verifies its sha256, mounts it and installs
#         Mirra.app into /Applications (override with INSTALL_DIR=...).
# Linux:  downloads the latest mirra_<version>_<arch>.deb, verifies its sha256 and
#         installs it with apt (pulls in adb, ffmpeg and the GTK4 runtime).
# Works both piped and standalone.
set -eu

REPO="FatemehMsp/mirra"
APP_NAME="Mirra"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

say() { printf '%s\n' "$*"; }
fail() { printf 'install: %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null 2>&1 || fail "curl is required."

say "Looking up the latest Mirra release ..."
json="$(curl -qfsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 \
    "https://api.github.com/repos/$REPO/releases/latest")" || fail "could not reach GitHub."

version="$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
[ -n "$version" ] || fail "no published release found."

os="$(uname -s)"
case "$os" in
    Darwin) install_macos "$json" "$version" ;;
    Linux)  install_linux "$json" "$version" ;;
    *) fail "Mirra runs on macOS or Linux; this is $os." ;;
esac

# --------------------------------------------------------------------------- macOS

install_macos() {
    json="$1"; version="$2"

    [ "$(uname -m)" = "arm64" ] || fail "Mirra for macOS requires an Apple-silicon Mac."

    dmg_url="$(printf '%s' "$json" | tr ',' '\n' | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\/Mirra\.dmg\)".*/\1/p' | head -n 1)"
    sha_url="$(printf '%s' "$json" | tr ',' '\n' | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\/Mirra\.dmg\.sha256\)".*/\1/p' | head -n 1)"
    [ -n "$dmg_url" ] || fail "release $version has no Mirra.dmg asset."

    cleanup() {
        if [ -n "${mnt:-}" ]; then hdiutil detach "$mnt" -quiet >/dev/null 2>&1 || true; fi
        rm -rf "${tmp:-}"
    }
    trap cleanup EXIT INT TERM
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/mirra-install.XXXXXX")"

    say "Downloading Mirra ${version} (macOS) ..."
    curl -qL --proto '=https' --proto-redir '=https' --connect-timeout 10 --progress-bar \
        -o "$tmp/Mirra.dmg" "$dmg_url" || fail "download failed."

    if [ -n "$sha_url" ]; then
        expected="$(curl -qfsSL --proto '=https' --proto-redir '=https' "$sha_url" | awk '{print $1; exit}')"
        actual="$(shasum -a 256 "$tmp/Mirra.dmg" | awk '{print $1}')"
        [ -n "$expected" ] && [ "$expected" = "$actual" ] || fail "checksum verification failed."
        say "Checksum verified."
    fi

    mnt="$tmp/mnt"
    mkdir -p "$mnt"
    hdiutil attach -nobrowse -quiet -mountpoint "$mnt" "$tmp/Mirra.dmg" >/dev/null \
        || fail "could not mount the disk image."
    src="$(find "$mnt" -maxdepth 2 -name "$APP_NAME.app" -type d | head -n 1)"
    [ -n "$src" ] || fail "Mirra.app was not found in the disk image."

    # Replace any running copy so the bundle is not in use while it is swapped.
    osascript -e 'quit app "Mirra"' >/dev/null 2>&1 || true
    sleep 1

    if [ -w "$INSTALL_DIR" ]; then
        rm -rf "$INSTALL_DIR/$APP_NAME.app"
        cp -R "$src" "$INSTALL_DIR/$APP_NAME.app"
    else
        say "Installing to $INSTALL_DIR requires sudo ..."
        sudo rm -rf "$INSTALL_DIR/$APP_NAME.app"
        sudo cp -R "$src" "$INSTALL_DIR/$APP_NAME.app"
    fi

    # Not notarized: clear the quarantine flag so the first launch is not blocked.
    xattr -dr com.apple.quarantine "$INSTALL_DIR/$APP_NAME.app" >/dev/null 2>&1 || true

    hdiutil detach "$mnt" -quiet >/dev/null 2>&1 || true
    mnt=""

    say "Installed Mirra $version to $INSTALL_DIR/$APP_NAME.app"
    open "$INSTALL_DIR/$APP_NAME.app" >/dev/null 2>&1 \
        && say "Launched. From now on the app updates itself (menu > Check for Updates, Cmd-U)." \
        || say "Open it from $INSTALL_DIR when you are ready."
}

# ---------------------------------------------------------------------------- Linux

install_linux() {
    json="$1"; version="$2"

    case "$(uname -m)" in
        x86_64) debarch=amd64 ;;
        aarch64) debarch=arm64 ;;
        *) fail "no Mirra Linux build for $(uname -m)." ;;
    esac

    # Newest mirra_*_<arch>.deb on the release (arch filter keeps arm64/x86_64 sorted by name).
    deb_url="$(printf '%s' "$json" | tr ',' '\n' \
        | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\/mirra_[^"]*_'"$debarch"'\.deb\)".*/\1/p' \
        | head -n 1)"
    [ -n "$deb_url" ] || fail "release $version has no .deb for $debarch."
    deb_name="${deb_url##*/}"
    sha_url="${deb_url}.sha256"

    tmp="$(mktemp -d "${TMPDIR:-/tmp}/mirra-install.XXXXXX")"
    trap 'rm -rf "${tmp:-}"' EXIT INT TERM

    say "Downloading Mirra ${version} (Linux $debarch) ..."
    curl -qL --proto '=https' --proto-redir '=https' --connect-timeout 10 --progress-bar \
        -o "$tmp/$deb_name" "$deb_url" || fail "download failed."

    expected="$(curl -qfsSL --proto '=https' --proto-redir '=https' "$sha_url" 2>/dev/null | awk '{print $1; exit}')"
    if [ -n "$expected" ]; then
        actual="$(sha256sum "$tmp/$deb_name" | awk '{print $1}')"
        [ "$expected" = "$actual" ] || fail "checksum verification failed."
        say "Checksum verified."
    fi

    say "Installing $deb_name (apt resolves adb, ffmpeg and GTK automatically) ..."
    if command -v apt-get >/dev/null 2>&1; then
        if [ "$(id -u)" = "0" ]; then
            apt-get install -y "$tmp/$deb_name" || fail "apt install failed."
        else
            sudo apt-get install -y "$tmp/$deb_name" || fail "apt install failed (sudo password?)."
        fi
    else
        fail "this Linux distro has no apt; install $deb_name with your package manager."
    fi

    say "Installed Mirra $version. Launch it from your app menu, or run: mirra"
}
