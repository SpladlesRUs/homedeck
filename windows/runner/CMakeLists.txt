cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "homedeck_win32.cpp"
  "empty_rescan_uia_peer.cpp"
  "library_rescanning_uia_peer.cpp"
  "settings_uia_peer.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# M88 crash diagnostics: emit a full PDB for the Release runner so minidumps
# from the Ally can be symbolized. /Zi only adds debug info to the objects and
# /DEBUG makes the linker write homedeck.pdb; /DEBUG would otherwise turn off
# /OPT:REF and /OPT:ICF, so they are restated to keep the shipped binary's
# optimization unchanged. The PDB goes to a separate folder
# (build/windows/x64/symbols/Release) so the release bundle stays PDB-free.
target_compile_options(${BINARY_NAME} PRIVATE "$<$<CONFIG:Release>:/Zi>")
target_link_options(${BINARY_NAME} PRIVATE
  "$<$<CONFIG:Release>:/DEBUG:FULL>"
  "$<$<CONFIG:Release>:/OPT:REF>"
  "$<$<CONFIG:Release>:/OPT:ICF>"
)
set_target_properties(${BINARY_NAME} PROPERTIES
  PDB_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/symbols"
)

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE
  "advapi32.lib"
  "dwmapi.lib"
  "shell32.lib"
  "ole32.lib"
  "user32.lib"
  "gdi32.lib"
  "comdlg32.lib"
  "windowscodecs.lib"
  "uiautomationcore.lib"
)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
