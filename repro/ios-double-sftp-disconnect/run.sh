#!/bin/bash
# Usage: run.sh [git ref or checkout directory ...]   Default: master
# Compiles ios/*.m from each one for macOS and runs connect, upload, disconnect
# against the sshd in test/integration/docker-compose.yml.
# Needs Docker, Xcode command line tools, cmake, and OpenSSL from Homebrew.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
ssl=${OPENSSL_DIR:-$(brew --prefix openssl)}
w=$here/build
mkdir -p "$w/inc"
[ $# -gt 0 ] || set -- master

# The NMSSH fork that bundles libssh2 1.11.0 for iOS, and the matching libssh2 source.
[ -d "$w/nmssh" ] || git clone -q https://github.com/aanah0/NMSSH.git "$w/nmssh"
git -C "$w/nmssh" checkout -q fdb2ee4f24ed5d6f2a6c213a3989026caf076d63
[ -d "$w/libssh2" ] || git -c advice.detachedHead=false clone -q --depth 1 -b libssh2-1.11.0 https://github.com/libssh2/libssh2.git "$w/libssh2"
ln -sfn "$w/nmssh/NMSSH" "$w/inc/NMSSH"

for kind in plain asan; do
  flags=""; [ $kind = plain ] || flags="-fsanitize=address -fno-omit-frame-pointer"
  cmake -S "$w/libssh2" -B "$w/lib-$kind" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_EXAMPLES=OFF -DBUILD_TESTING=OFF -DCRYPTO_BACKEND=OpenSSL -DOPENSSL_ROOT_DIR="$ssl" \
    -DCMAKE_C_FLAGS="-g $flags" > "$w/lib-$kind.log" 2>&1
  cmake --build "$w/lib-$kind" -j4 >> "$w/lib-$kind.log" 2>&1
done

compose() { docker compose -f "$repo/test/integration/docker-compose.yml" "$@"; }
compose up -d
trap 'compose down' EXIT
for _ in $(seq 30); do [[ $(nc -w 2 127.0.0.1 2222 < /dev/null 2>/dev/null) == SSH* ]] && break; sleep 1; done

N=$w/nmssh/NMSSH
for ref in "$@"; do
  name=${ref//\//-}; src=$w/src-$name; mkdir -p "$src"
  for f in RNSSHClient.h RNSSHClient.m SSHClient.h SSHClient.m; do
    if [ -d "$ref/ios" ]; then cp "$ref/ios/$f" "$src/$f"; else git -C "$repo" show "$ref:ios/$f" > "$src/$f"; fi
  done
  for kind in plain asan; do
    flags=(-g); [ $kind = plain ] || flags+=(-fsanitize=address -fno-omit-frame-pointer)
    clang "${flags[@]}" -fobjc-arc -w -I "$here/stubs" -I "$w/inc" -I "$w/libssh2/include" \
      -I "$N" -I "$N/Config" -I "$N/Protocols" -I "$src" \
      "$here/main.m" "$src"/*.m "$N"/*.m "$N"/Config/*.[mc] "$w/lib-$kind/src/libssh2.a" \
      -L "$ssl/lib" -lssl -lcrypto -lz -framework Foundation -framework CFNetwork -o "$w/$kind-$name"
  done
  crashed=0
  for _ in $(seq 20); do "$w/plain-$name" sftp > "$w/plain-$name.log" 2>&1 || crashed=$((crashed + 1)); done 2>/dev/null
  echo "$ref: $crashed of 20 normal runs failed"
  "$w/asan-$name" sftp > "$w/asan-$name.log" 2>&1 || true
  echo "$ref: $(grep SUMMARY "$w/asan-$name.log" || echo 'AddressSanitizer reported nothing') ($w/asan-$name.log)"
done
