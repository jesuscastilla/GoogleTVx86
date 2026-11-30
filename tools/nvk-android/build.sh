#!/bin/sh
# Build Mesa's NVIDIA Vulkan driver (NVK) as an Android vendor Vulkan HAL ("vulkan.nouveau.so",
# x86_64) with the NDK + Rust, for NVIDIA GPUs (Kepler..Blackwell, e.g. the GTX 970 GM204) behind
# the nouveau kernel driver. Hook integration (F2): bind over /vendor/lib64/hw/vulkan.ranchu.so or
# add via a tmpfs overlay; Android's Vulkan loader enumerates vulkan.<name>.so in the hw dir.
#
#   tools/nvk-android/build.sh [OUT_DIR]
#
# Reuses the docker volume gbos-swsr (NDK r30, AOSP headers, Mesa and libdrm checkouts fetched by
# tools/radv-android/build.sh -- run that once first, or let this script fail with a clear message).
# Adds Rust to the build container: the NAK shader compiler is written in Rust
# (src/nouveau/compiler/nak/*.rs) and meson cross-compiles it for Android (rustup target
# x86_64-linux-android). No LLVM: NAK is NVK's own compiler.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$HERE/../../build/nvk}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
docker build --platform linux/amd64 -q -t gbos-nvkbuild - <<'DOCKERFILE' >/dev/null
FROM --platform=linux/amd64 gbos-radvbuild:latest
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends clang libclang-dev bindgen >/dev/null \
 && curl -fsSL https://sh.rustup.rs -o /tmp/rustup.sh && sh /tmp/rustup.sh -y --profile minimal \
    --default-toolchain stable --target x86_64-linux-android >/dev/null 2>&1 \
 && rm -rf /var/lib/apt/lists/* /tmp/rustup.sh
ENV PATH=/root/.cargo/bin:$PATH
WORKDIR /w
DOCKERFILE
docker volume create gbos-swsr >/dev/null
docker run --rm --platform linux/amd64 -e KEEP_BUILD="${KEEP_BUILD:-0}" -v gbos-swsr:/w -v "$HERE":/h:ro -v "$OUT":/out gbos-nvkbuild sh -ec '
  set -e
  cd /w
  NDK=/w/android-ndk-r30
  [ -d $NDK ] || { echo "missing $NDK: run tools/radv-android/build.sh once first"; exit 1; }
  [ -d /w/aosp ] || { echo "missing /w/aosp: run tools/radv-android/build.sh once first"; exit 1; }
  A=/w/aosp
  INC="$A/libhardware/include:$A/libhardware/include_all:$A/core/libcutils/include:$A/core/libsync/include:$A/core/libsystem/include:$A/core/libutils/include:$A/core/liblog/include:$A/core/libvndksupport/include:$A/native/libs/nativewindow/include:$A/native/libs/arect/include:$A/native/vulkan/include"
  export CPLUS_INCLUDE_PATH=$INC C_INCLUDE_PATH=$INC
  # Same pinned commits as tools/radv-android/build.sh (shared checkouts in this persistent volume).
  MESA_TAG=b888682cba909c477f405e377cee881ca68e289d
  DRM_TAG=libdrm-2.4.133
  MESA_URL=https://gitlab.freedesktop.org/mesa/mesa.git
  if [ -d mesa/.git ]; then
    git -C mesa fetch -q --depth 1 "$MESA_URL" $MESA_TAG
    git -C mesa checkout -q -f $MESA_TAG
  else
    rm -rf mesa
    git init -q mesa
    git -C mesa fetch -q --depth 1 "$MESA_URL" $MESA_TAG
    git -C mesa checkout -q -f FETCH_HEAD
  fi
  if [ -d drm/.git ]; then
    git -C drm fetch -q --depth 1 origin tag $DRM_TAG
    git -C drm checkout -q -f $DRM_TAG
  else
    rm -rf drm
    git clone -q --depth 1 --branch $DRM_TAG https://gitlab.freedesktop.org/mesa/drm.git drm
  fi
  TC=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
  SDK=34
  cat > cross-nvk.txt <<EOF
[binaries]
ar = "$TC/llvm-ar"
c = ["$TC/x86_64-linux-android$SDK-clang", "-fno-exceptions", "-fno-unwind-tables", "-fno-asynchronous-unwind-tables"]
cpp = ["$TC/x86_64-linux-android$SDK-clang++", "-fno-exceptions", "-fno-unwind-tables", "-fno-asynchronous-unwind-tables", "-static-libstdc++"]
c_ld = "lld"
cpp_ld = "lld"
strip = "$TC/llvm-strip"
pkg-config = "pkgconf"
rust = ["rustc", "--target", "x86_64-linux-android"]
[host_machine]
system = "android"
cpu_family = "x86_64"
cpu = "x86_64"
endian = "little"
[properties]
needs_exe_wrapper = true
EOF
  # meson wants single quotes in machine files
  tr "\042" "\047" < cross-nvk.txt > cross-nvk.tmp && mv cross-nvk.tmp cross-nvk.txt
  # libdrm with nouveau (static, so the HAL has no extra .so to ship; the NVK winsys is libdrm_nouveau)
  rm -rf /w/drm-nvk /w/sys-nvk; mkdir -p /w/sys-nvk
  meson setup drm-nvk drm --cross-file cross-nvk.txt --prefix=/w/sys-nvk --libdir=lib --default-library=static -Dintel=disabled -Dradeon=disabled -Damdgpu=disabled -Dnouveau=enabled \
    -Dvmwgfx=disabled -Dfreedreno=disabled -Dvc4=disabled -Detnaviv=disabled -Dexynos=disabled -Domap=disabled -Dtegra=disabled \
    -Dudev=false -Dcairo-tests=disabled -Dvalgrind=disabled -Dtests=false -Dman-pages=disabled -Dinstall-test-programs=false >/w/nvk-drm-setup.log 2>&1 || { tail -40 /w/nvk-drm-setup.log; exit 1; }
  ninja -C drm-nvk install >/w/nvk-drm-build.log 2>&1 || { tail -40 /w/nvk-drm-build.log; exit 1; }
  export PKG_CONFIG_PATH=/w/sys-nvk/lib/pkgconfig PKG_CONFIG_LIBDIR=/w/sys-nvk/lib/pkgconfig
  cd mesa
  BUILD_KEY=$MESA_TAG-$DRM_TAG
  [ -f /w/nvk-mesa-build-key ] && [ "$(cat /w/nvk-mesa-build-key)" = "$BUILD_KEY" ] || rm -rf /w/mesa-nvk
  [ "${KEEP_BUILD:-0}" = 1 ] || rm -rf /w/mesa-nvk
  [ -d /w/mesa-nvk ] || meson setup /w/mesa-nvk . --cross-file /w/cross-nvk.txt --prefix=/w/nvk-out --buildtype=release -Db_ndebug=true -Dstrip=true \
    -Dc_args="-I/w/sys-nvk/include -I/w/sys-nvk/include/libdrm" -Dcpp_args="-I/w/sys-nvk/include -I/w/sys-nvk/include/libdrm" -Dplatforms=android -Dandroid-stub=true -Dplatform-sdk-version=$SDK -Dandroid-libbacktrace=disabled -Dcpp_rtti=false \
    -Dvulkan-drivers=nouveau -Dgallium-drivers= -Dllvm=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dgbm=disabled -Dglx=disabled \
    -Dglvnd=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dshader-cache=enabled -Dbuild-tests=false -Dvulkan-layers= \
    -Dvideo-codecs= -Dgallium-va=disabled -Dxlib-lease=disabled -Dzstd=disabled -Dperfetto=false -Dmicrosoft-clc=disabled \
    -Dintel-rt=disabled -Dteflon=false -Dgallium-rusticl=false -Dtools= >/w/nvk-mesa-setup.log 2>&1 || { tail -60 /w/nvk-mesa-setup.log; exit 1; }
  echo "$BUILD_KEY" > /w/nvk-mesa-build-key
  ninja -C /w/mesa-nvk -j"$(nproc)" >/w/nvk-mesa-build.log 2>&1 || { tail -60 /w/nvk-mesa-build.log; exit 1; }
  find /w/mesa-nvk -name "libvulkan_nouveau.so" -exec ls -l {} \;
  F=$(find /w/mesa-nvk -name "libvulkan_nouveau.so" | head -n 1)
  $TC/llvm-strip --strip-unneeded -o /out/vulkan.nouveau.so "$F"
  ls -l /out/vulkan.nouveau.so; sha256sum /out/vulkan.nouveau.so
'
