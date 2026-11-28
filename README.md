# BOOM: UZDoom in the browser

This repo runs [UZDoom](https://github.com/UZDoom/UZDoom) (the GZDoom successor) in a web page. The engine is
compiled to **WebAssembly** and renders through UZDoom's GLES backend on **WebGL 2**. You host your WAD/PK3
mod as static files. Visitors open the page, give it an IWAD, and play.

![Freedoom MAP01 running in the browser with the example ZScript mod](docs/screenshot-map01.png)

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

The patches in `web/patches/` touch 19 files. Without them, UZDoom builds for wasm but can't run in a browser:

- **Backend:** default to the GLES backend and request an ES 3.0 context, which maps to WebGL 2.
- **Shaders:** compile `shaders_gles` as `#version 300 es`, with macros mapping
  `attribute`/`varying`/`texture2D`/`gl_FragColor`. WebGL rejects the GLSL ES 1.00 versions because they
  index uniform arrays dynamically.
- **Textures:** WebGL has no BGRA upload format, so textures are swizzled to RGBA on the CPU. Unsized
  `GL_ALPHA` textures don't get mipmaps.
- **Framebuffers:** use packed `DEPTH24_STENCIL8`, because WebGL requires depth and stencil to be one image.
  Readbacks (screenshots, save thumbnails) use RGBA.
- **Vertex attributes:** the `uvec4` bone-selector attribute is bound with the integer API, and its
  generic value is set when the array is disabled.
- **Main loop:** yield to the browser in `SwapBuffers` and in the sleep, tic-wait and frame-limiter paths
  (`emscripten_sleep` + Asyncify).
- **Dialogs:** skip the native ZWidget IWAD launcher. Fatal errors go to the page instead of the ZWidget
  error window, which can't appear in a browser.
- **libc++:** fix a few missing includes and `std::char_traits<unsigned char>` uses.

## Status

Tested in headless Chromium (SwiftShader WebGL 2) with Freedoom Phase 2 and `example-mod.pk3`:

- [x] Boots, loads the IWAD and PK3s, compiles ZScript, runs the title loop
- [x] Renders 3D levels through WebGL 2 (MAP01), HUD, menus
- [x] ZScript event handlers from a hosted mod run (`RenderOverlay`, `WorldLoaded`)
- [x] Keyboard and mouse input
- [ ] Sound and music (built with `NO_OPENAL` for now)
- [ ] Real-GPU browsers and performance tuning (Asyncify adds overhead; JSPI would be leaner once
      Firefox ships it)
