#!/bin/sh
# Installs the Static Linux SDK that matches the pinned Swift toolchain, for cross-compiling
# SwiftChess for x86_64 and aarch64 Linux (musl, fully static), and adds the GL headers to its
# aarch64 sysroot. Run it as root on Debian or Ubuntu with that toolchain, for example in the
# swift:6.4-trixie image:
#
#     docker run --rm -it -v swift-sdks:/root/.swiftpm -v "$PWD":/src -w /src swift:6.4-trixie Scripts/linux-sdk.sh
#
# The SDK's version must match the compiler's exactly. The checksum comes from swift.org's
# release list (swiftlang/swift-org-website, _data/builds/swift_releases.yml).
set -e
swift_version=6.4.3
sdk_version=0.1.0
checksum=529e6982974de78793c8348c1459105a772f54b464a51edf074e5b9c4bfe7c73
sdk_id=swift-${swift_version}-RELEASE_static-linux-${sdk_version}

installed=$(swift --version 2>&1 | sed -n 's/.*Swift version \([0-9.]*\).*/\1/p' | head -1)
if [ "$installed" != "$swift_version" ]; then
    echo "Swift $swift_version is needed; this is $installed." >&2
    exit 1
fi
if swift sdk list | grep -qx "$sdk_id"; then
    echo "$sdk_id is installed."
else
    swift sdk install \
        "https://download.swift.org/swift-${swift_version}-release/static-sdk/swift-${swift_version}-RELEASE/${sdk_id}.artifactbundle.tar.gz" \
        --checksum "$checksum"
fi

# The aarch64 sysroot gets the OpenGL, OpenGL ES and EGL headers, from Debian's libglvnd
# packages (libgl-dev, libegl-dev, libgles-dev): GL/, KHR/, EGL/, GLES/, GLES2/ and GLES3/.
# Headers only: the libraries are loaded at run time, and a static musl program can't load them.
# EGL/eglplatform.h includes X11/Xlib.h unless EGL_NO_X11 is defined, and the SDK has no X11.
gl_packages="libgl-dev libegl-dev libgles-dev"
sysroot=$(swift sdk configure --show-configuration "$sdk_id" aarch64-swift-linux-musl \
    | sed -n 's/^sdkRootPath: //p')
if [ -z "$sysroot" ] || [ ! -d "$sysroot/usr/include" ]; then
    echo "Can't find the aarch64 sysroot of $sdk_id." >&2
    exit 1
fi
marker="$sysroot/usr/include/.gl-headers"
if [ -f "$marker" ]; then
    echo "GL headers in the aarch64 sysroot: $(cat "$marker")"
else
    work=$(mktemp -d)
    # apt downloads as the _apt user, which needs to write to the folder.
    if id _apt >/dev/null 2>&1; then
        chown _apt "$work"
    fi
    if [ "$(dpkg --print-architecture)" != arm64 ]; then
        dpkg --add-architecture arm64
    fi
    apt-get update -qq
    (cd "$work" && apt-get download -qq $(for package in $gl_packages; do echo "$package:arm64"; done))
    for deb in "$work"/*.deb; do
        dpkg-deb -x "$deb" "$work/root"
    done
    for folder in GL KHR EGL GLES GLES2 GLES3; do
        rm -rf "$sysroot/usr/include/$folder"
        cp -R "$work/root/usr/include/$folder" "$sysroot/usr/include/$folder"
    done
    for deb in "$work"/*.deb; do
        echo "$(dpkg-deb -f "$deb" Package) $(dpkg-deb -f "$deb" Version)"
    done | paste -sd',' > "$marker"
    rm -rf "$work"
    echo "GL headers added to the aarch64 sysroot: $(cat "$marker")"
fi
swift sdk list
