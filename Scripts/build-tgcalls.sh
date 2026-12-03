#!/usr/bin/env bash
# Builds tg_owt (Telegram's WebRTC fork) and tgcalls for arm64 into .tools/tgcalls, using the same
# tgcalls revision tdesktop pins. Needs: brew install cmake ninja nasm opus ffmpeg libvpx openssl@3 jpeg-turbo openh264
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.tools/tgcalls"
TGCALLS_REV="${TGCALLS_REV:-f0bffbb7ba91a4b95136f9bd9354d3eae9226b7a}"
BREW="$(brew --prefix)"
JOBS="$(sysctl -n hw.ncpu)"
mkdir -p "$WORK"

step() { echo "==> $*"; }

step "Fetching tg_owt"
if [ ! -d "$WORK/tg_owt/.git" ]; then
  git clone --depth 1 --recurse-submodules --shallow-submodules -j8 \
    https://github.com/desktop-app/tg_owt.git "$WORK/tg_owt"
fi

step "Fetching tgcalls @ $TGCALLS_REV"
if [ ! -d "$WORK/tgcalls/.git" ]; then
  mkdir -p "$WORK/tgcalls"
  git -C "$WORK/tgcalls" init -q
  git -C "$WORK/tgcalls" remote add origin https://github.com/TelegramMessenger/tgcalls.git
  git -C "$WORK/tgcalls" fetch --depth 1 origin "$TGCALLS_REV"
  git -C "$WORK/tgcalls" checkout -q FETCH_HEAD
fi

step "Fetching rnnoise (desktop-app fork with opus symbol prefixing)"
if [ ! -d "$WORK/rnnoise/.git" ]; then
  git clone --depth 1 --branch cmake https://github.com/desktop-app/rnnoise.git "$WORK/rnnoise"
fi

step "Configuring tg_owt"
cmake -S "$WORK/tg_owt" -B "$WORK/tg_owt/out" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DCMAKE_INSTALL_PREFIX="$WORK/install" \
  -DTG_OWT_SPECIAL_TARGET=mac \
  -DTG_OWT_BUILD_AUDIO_BACKENDS=OFF \
  -DTG_OWT_USE_PIPEWIRE=OFF -DTG_OWT_USE_X11=OFF \
  -DTG_OWT_LIBJPEG_INCLUDE_PATH="$BREW/opt/jpeg-turbo/include" \
  -DTG_OWT_OPENSSL_INCLUDE_PATH="$BREW/opt/openssl@3/include" \
  -DTG_OWT_OPUS_INCLUDE_PATH="$BREW/opt/opus/include/opus" \
  -DTG_OWT_LIBVPX_INCLUDE_PATH="$BREW/opt/libvpx/include" \
  -DTG_OWT_OPENH264_INCLUDE_PATH="$BREW/opt/openh264/include" \
  -DTG_OWT_FFMPEG_INCLUDE_PATH="$BREW/opt/ffmpeg@8/include"

step "Building tg_owt"
cmake --build "$WORK/tg_owt/out" -j "$JOBS"
cmake --install "$WORK/tg_owt/out"
step "tg_owt done"
