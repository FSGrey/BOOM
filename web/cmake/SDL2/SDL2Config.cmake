# Shim so UZDoom's find_package(SDL2 CONFIG) resolves to Emscripten's SDL2 port.
if(NOT TARGET SDL2::SDL2)
  add_library(SDL2::SDL2 INTERFACE IMPORTED)
  set_target_properties(SDL2::SDL2 PROPERTIES
    INTERFACE_COMPILE_OPTIONS "-sUSE_SDL=2"
    INTERFACE_LINK_OPTIONS "-sUSE_SDL=2")
endif()
set(SDL2_FOUND TRUE)
