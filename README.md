# BOOM: UZDoom in the browser

This repo runs [UZDoom](https://github.com/UZDoom/UZDoom) (the GZDoom successor) in a web page. The engine is
compiled to **WebAssembly** and renders through UZDoom's GLES backend on **WebGL 2**. You host your WAD/PK3
mod as static files. Visitors open the page, give it an IWAD, and play.

```
uzdoom/                 UZDoom upstream, git submodule (unmodified; patches applied at build time)
web/patches/            Emscripten/WebGL 2 port patches for UZDoom
web/build.sh            one-shot build: toolchain + deps + engine -> web/dist
web/index.html          launcher page (IWAD picker, hosted mod loader, saves in IndexedDB)
web/mod.json            what your hosted page loads
web/mod/                put your mod's .pk3/.wad files here
web/example-mod/        tiny ZScript mod used as a smoke test / template
web/serve.py            local server with the required COOP/COEP headers
web/coi-serviceworker.js  adds those headers on hosts that can't (GitHub Pages)
```

## Build

```sh
git clone --recursive <this repo> && cd BOOM
sudo apt install cmake ninja-build python3 g++ libsdl2-dev libvpx-dev   # host tools only
./web/build.sh
python3 web/serve.py        # http://localhost:8080
```

`build.sh` fetches emsdk, SDL2, libvpx and gcem with `git clone` into `web/.deps/`. It builds UZDoom's host
code generators (lemon, re2c) natively, applies `web/patches/` to the submodule, and then cross-compiles
everything. Expect about 30 minutes on 4 cores the first time. The output is `web/dist/`.

## Host your mod

1. Drop your files in `web/mod/`, e.g. `web/mod/mymod.pk3`.
2. Edit `web/mod.json`:
   ```json
   {
     "title": "My Mod",
     "iwad": null,
     "files": ["mod/mymod.pk3"],
     "args": ["+map", "MAP01"]
   }
   ```
   - `iwad: null` makes visitors supply their own IWAD (doom2.wad, freedoom2.wad, …). Don't host commercial
     IWADs. You *can* host [Freedoom](https://freedoom.github.io/) (BSD licensed): put `freedoom2.wad` in
     `web/mod/` and set `"iwad": "mod/freedoom2.wad"`.
   - `files` load in order as `-file` arguments. `args` are extra UZDoom command-line arguments.
3. Re-run the staging step (`./web/build.sh` is incremental) and upload `web/dist/` to any static host.

### Hosting requirements

- **Cross-origin isolation.** The engine uses threads, so it needs `SharedArrayBuffer`, which requires these
  headers:
  `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp`.
  Set them on your server (Netlify/Cloudflare Pages `_headers`, nginx `add_header`, …). On GitHub Pages,
  `coi-serviceworker.js` adds them automatically after one reload.
- **HTTPS** (or localhost).
- **Browser:** a recent Chrome/Edge or Firefox. The build is **wasm64 (Memory64)** because UZDoom refuses
  to run as a 32-bit program. Safari doesn't support Memory64 yet.

## Controls and notes

- Click the game to capture the mouse. `~` opens the UZDoom console. **Shift+F12** shows the raw engine log.
- Saves and `uzdoom.ini` persist in the browser's IndexedDB.
- **No sound yet.** The build uses `NO_OPENAL`. Wiring OpenAL to Emscripten's Web Audio backend is the next step.
- Video cutscenes (VP8/VP9 via libvpx) are compiled in. The Vulkan and desktop OpenGL backends aren't.
- The main loop is unchanged. Asyncify lets it yield to the browser once per frame.

## How the port works

The patches in `web/patches/` touch 13 files. They make these changes:

- Default to the GLES backend and request an ES 3.0 context, which maps to WebGL 2.
- Yield to the browser in `SwapBuffers` and in UZDoom's sleep and tic-wait paths (`emscripten_sleep`).
- Skip the native ZWidget IWAD launcher, because the web page picks the IWAD.
- Fix a few missing includes and `std::char_traits<unsigned char>` uses that libc++ rejects.
