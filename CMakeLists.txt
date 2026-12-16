# Builds the chess modules as shared Swift libraries, engine-match and sjeng,
# the engine they play against, for a system image (Buildroot and the like).
# They install as one app bundle, lib/linux-app/com.colemancda.chess.app,
# with engine-match on the path; CHESS_APP_BUNDLE=OFF installs the libraries
# where the compiler finds them instead, for other programs to link.
#
# SwiftPM (Package.swift) stays the way to develop and test the game, and
# Xcode the way to build the app. ChessBoard3D, which needs SceneKit, is left
# out until swift-scene stands in for it.

cmake_minimum_required(VERSION 3.22...4.2)

if(POLICY CMP0157)
  # Swift's new build model: modules are emitted on their own, in parallel.
  cmake_policy(SET CMP0157 NEW)
endif()

project(SwiftChess
  LANGUAGES Swift)

option(BUILD_SHARED_LIBS "Build shared libraries" ON)

set(CMAKE_Swift_LANGUAGE_VERSION 6)

set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_Swift_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/swift)

list(APPEND CMAKE_MODULE_PATH ${PROJECT_SOURCE_DIR}/cmake/modules)
include(ChessSupport)

# Rules, notation and game files.
chess_add_library(ChessCore)

# The engine protocol, and sjeng run as a separate process through
# swift-subprocess, which is found where the compiler finds its own modules.
chess_add_library(ChessEngine)
target_link_libraries(ChessEngine PUBLIC ChessCore Subprocess System)

# The engine in Swift, in the program's own process.
chess_add_library(ChessSearch)
target_link_libraries(ChessSearch PUBLIC ChessCore ChessEngine)

# Game flow: players, turns, the engine as an opponent, hints, take-backs.
chess_add_library(ChessGame)
target_link_libraries(ChessGame PUBLIC ChessCore ChessEngine)

# Plays SwiftEngine against sjeng or itself, to measure and tune its levels.
add_executable(engine-match ${PROJECT_SOURCE_DIR}/Sources/EngineMatch/main.swift)
target_link_libraries(engine-match PRIVATE ChessCore ChessEngine ChessSearch)

# sjeng, from its submodule, built as part of this project, so the bundle
# carries its own engine. Without the submodule, sjeng is looked for on PATH.
option(CHESS_BUILD_SJENG "Build sjeng from External/sjeng"
  ${CHESS_APP_BUNDLE})
if(CHESS_BUILD_SJENG)
  if(NOT EXISTS ${PROJECT_SOURCE_DIR}/External/sjeng/CMakeLists.txt)
    message(FATAL_ERROR "External/sjeng is missing: run git submodule update --init, or set CHESS_BUILD_SJENG=OFF")
  endif()
  if(CHESS_APP_BUNDLE)
    set(SJENG_INSTALL_BINDIR ${CHESS_BUNDLE_DIR}/bin/${CHESS_BUNDLE_ARCH})
  endif()
  add_subdirectory(External/sjeng)
endif()

if(CHESS_APP_BUNDLE)
  set(CHESS_VERSION "0.1" CACHE STRING "The app's version, in its manifest")
  set(CHESS_BUILD "1" CACHE STRING "The app's build number, in its manifest")

  # engine-match beside sjeng, which it runs, in the bundle's bin/<arch>.
  set_target_properties(engine-match PROPERTIES
    BUILD_WITH_INSTALL_RPATH ON
    INSTALL_RPATH "\$ORIGIN/../../lib/${CHESS_BUNDLE_ARCH}")
  install(TARGETS engine-match
    RUNTIME DESTINATION ${CHESS_BUNDLE_DIR}/bin/${CHESS_BUNDLE_ARCH})

  # sjeng's settings and opening book, which a game copies to the engine's
  # working directory.
  install(FILES
      ${PROJECT_SOURCE_DIR}/Resources/sjeng/sjeng.rc
      ${PROJECT_SOURCE_DIR}/Resources/sjeng/normal.opn
    DESTINATION ${CHESS_BUNDLE_DIR}/resources/sjeng)

  configure_file(${PROJECT_SOURCE_DIR}/Bundle/manifest.json.in
    ${CMAKE_BINARY_DIR}/manifest.json @ONLY)
  install(FILES ${CMAKE_BINARY_DIR}/manifest.json
    DESTINATION ${CHESS_BUNDLE_DIR})
  install(PROGRAMS ${PROJECT_SOURCE_DIR}/Bundle/run.sh
    DESTINATION ${CHESS_BUNDLE_DIR})

  # engine-match on the path, which starts the bundle.
  install(CODE "
    file(MAKE_DIRECTORY \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/bin\")
    file(CREATE_LINK \"../${CHESS_BUNDLE_DIR}/run.sh\"
      \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/bin/engine-match\" SYMBOLIC)")
else()
  install(TARGETS engine-match RUNTIME DESTINATION bin)
  install(FILES
      ${PROJECT_SOURCE_DIR}/Resources/sjeng/sjeng.rc
      ${PROJECT_SOURCE_DIR}/Resources/sjeng/normal.opn
    DESTINATION share/swift-chess/sjeng)
endif()
