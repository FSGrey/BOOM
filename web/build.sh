#!/usr/bin/env bash
# Build UZDoom for the browser (WebAssembly Memory64 + WebGL 2) and stage web/dist.
#
#   ./web/build.sh            full build
#   JOBS=8 ./web/build.sh     control parallelism
#
# Needs: git, cmake >= 3.18, ninja, python3, a host C/C++ compiler, SDL2 + libvpx dev
# headers for the host tool build (apt install libsdl2-dev libvpx-dev).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEB="$ROOT/web"
DEPS="$WEB/.deps"
SRC="$ROOT/uzdoom"
NATIVE="$ROOT/build-native"
OUT="$ROOT/build-web"
DIST="$WEB/dist"
JOBS="${JOBS:-$(nproc)}"
EMSDK_VERSION="${EMSDK_VERSION:-latest}"
SDL2_TAG="release-2.32.10"

mkdir -p "$DEPS"
clone() { [ -d "$2" ] || git clone -q --depth 1 ${3:+-b "$3"} "$1" "$2"; }

echo "==> UZDoom submodule"
git -C "$ROOT" submodule update --init --depth 1 uzdoom
if ! git -C "$SRC" diff --quiet; then
  echo "    uzdoom/ already has local changes, assuming patches are applied"
else
  for p in "$WEB"/patches/*.patch; do git -C "$SRC" apply "$p"; done
fi

echo "==> Dependencies (git clones; plain archive downloads may be blocked on some networks)"
clone https://github.com/emscripten-core/emsdk.git "$DEPS/emsdk"
clone https://github.com/kthohr/gcem.git "$DEPS/gcem"
clone https://github.com/libsdl-org/SDL.git "$DEPS/SDL2" "$SDL2_TAG"
clone https://github.com/webmproject/libvpx.git "$DEPS/libvpx"
if [ ! -f "$DEPS/emsdk/.emscripten" ]; then
  "$DEPS/emsdk/emsdk" install "$EMSDK_VERSION"
  "$DEPS/emsdk/emsdk" activate "$EMSDK_VERSION"
fi

echo "==> Host tools (lemon, re2c)"
if [ ! -f "$NATIVE/ImportExecutables.cmake" ]; then
  cmake -S "$SRC" -B "$NATIVE" -G Ninja -DCMAKE_BUILD_TYPE=Release -DHAVE_VULKAN=OFF \
    -DGCEM_INCLUDE_DIR="$DEPS/gcem/include"
  ninja -C "$NATIVE" lemon re2c
fi

# shellcheck disable=SC1091
source "$DEPS/emsdk/emsdk_env.sh" >/dev/null
export EMCC_LOCAL_PORTS="sdl2=$DEPS/SDL2"
WASMFLAGS="-sMEMORY64=1 -pthread -fexceptions"

echo "==> libvpx (wasm64)"
if [ ! -f "$DEPS/libvpx-install/lib/libvpx.a" ]; then
  mkdir -p "$DEPS/libvpx-build"
  (cd "$DEPS/libvpx-build" &&
    CFLAGS="$WASMFLAGS -O2" CXXFLAGS="$WASMFLAGS -O2" LDFLAGS="-sMEMORY64=1" \
    emconfigure "$DEPS/libvpx/configure" --target=generic-gnu --prefix="$DEPS/libvpx-install" \
      --disable-examples --disable-tools --disable-docs --disable-unit-tests \
      --disable-vp8-encoder --disable-vp9-encoder --disable-multithread --disable-runtime-cpu-detect &&
    emmake make -j"$JOBS" && emmake make install) || true
  [ -f "$DEPS/libvpx-install/lib/libvpx.a" ] || { echo "libvpx build failed"; exit 1; }
fi

echo "==> UZDoom (wasm64 + WebGL 2)"
LINKFLAGS="$WASMFLAGS \
  -sASYNCIFY=1 -sASYNCIFY_STACK_SIZE=1048576 \
  -sALLOW_MEMORY_GROWTH=1 -sINITIAL_MEMORY=512MB -sMAXIMUM_MEMORY=8GB -sSTACK_SIZE=8MB \
  -sPTHREAD_POOL_SIZE=8 -sPTHREAD_POOL_SIZE_STRICT=0 \
  -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2 -sFULL_ES3=1 -sGL_ENABLE_GET_PROC_ADDRESS=1 \
  -sFORCE_FILESYSTEM=1 -lidbfs.js -sEXIT_RUNTIME=0 -sINVOKE_RUN=0 \
  -sEXPORTED_RUNTIME_METHODS=FS,callMain,addRunDependency,removeRunDependency \
  -sENVIRONMENT=web,worker"
emcmake cmake -S "$SRC" -B "$OUT" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DFORCE_CROSSCOMPILE=ON -DIMPORT_EXECUTABLES="$NATIVE/ImportExecutables.cmake" -DFORCE_NO_LTO=ON \
  -DSDL2_DIR="$WEB/cmake/SDL2" -DHAVE_VULKAN=OFF -DHAVE_GLES2=ON -DNO_OPENAL=ON -DDYN_OPENAL=OFF \
  -DGCEM_INCLUDE_DIR="$DEPS/gcem/include" \
  -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_ZLIB=ON \
  -DVPX_INCLUDE_DIR="$DEPS/libvpx-install/include" -DVPX_LIBRARIES="$DEPS/libvpx-install/lib/libvpx.a" \
  -DCMAKE_C_FLAGS="$WASMFLAGS" -DCMAKE_CXX_FLAGS="$WASMFLAGS" \
  -DCMAKE_EXE_LINKER_FLAGS="$LINKFLAGS"
ninja -C "$OUT" -j"$JOBS"

echo "==> Staging $DIST"
rm -rf "$DIST"; mkdir -p "$DIST/engine"
cp "$OUT"/uzdoom.js "$OUT"/uzdoom.wasm "$DIST/"
[ -f "$OUT/uzdoom.worker.js" ] && cp "$OUT/uzdoom.worker.js" "$DIST/"
cp "$WEB/index.html" "$WEB/coi-serviceworker.js" "$DIST/"
cp "$WEB/mod.json" "$DIST/"
mkdir -p "$DIST/mod"
(cd "$WEB/example-mod" && python3 -c 'import sys,zipfile,os; z=zipfile.ZipFile(sys.argv[1],"w",zipfile.ZIP_DEFLATED); [z.write(f) for f in sorted(os.listdir("."))]' "$DIST/mod/example-mod.pk3")
if [ -d "$WEB/mod" ]; then cp -r "$WEB/mod/." "$DIST/mod/"; fi
( cd "$OUT" && ls *.pk3 ) > "$DIST/engine.list"
cp "$OUT"/*.pk3 "$DIST/engine/"
python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read().split()))' "$DIST/engine.list" > "$DIST/engine.json"
rm "$DIST/engine.list"
echo "Done. Run: python3 web/serve.py   then open http://localhost:8080"
