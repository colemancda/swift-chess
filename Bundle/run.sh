#!/bin/sh
# Starts the bundle's program (BundleFormat.md §6.3): picks the architecture,
# sets the working directory to the bundle root and runs it. The Swift runtime
# is the system's. It works through a symlink, such as /usr/bin/engine-match.
self=$(readlink -f -- "$0")
here=$(CDPATH= cd -- "$(dirname -- "$self")" && pwd)
case "$(uname -m)" in
aarch64|arm64) arch=arm64 ;;
x86_64|amd64) arch=x86_64 ;;
i?86) arch=i386 ;;
armv7*) arch=armv7 ;;
armv6*) arch=armv6 ;;
armv5*) arch=armv5 ;;
ppc) arch=ppc ;;
*) echo "unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac
exe=$(sed -n 's/.*"executable" *: *"\([^"]*\)".*/\1/p' "$here/manifest.json")
bin=$here/bin/$arch/$exe
[ -x "$bin" ] || { echo "no $exe for $arch in this bundle" >&2; exit 1; }
[ -d "$here/lib/$arch" ] && export LD_LIBRARY_PATH=$here/lib/$arch${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export BUNDLE_PATH=$here
# A file named from the folder it's run in is still that file after the cd.
for argument do
  shift
  case "$argument" in
  /*|-*) ;;
  *) if [ -e "$argument" ]; then argument=$PWD/$argument; fi ;;
  esac
  set -- "$@" "$argument"
done
cd "$here"
exec "$bin" "$@"
