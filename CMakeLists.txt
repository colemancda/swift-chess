# Builds the chess modules as shared Swift libraries, and engine-match, for a
# system image (Buildroot and the like), where Swift modules live in the
# compiler's resource directory and programs link them like the system's own
# libraries. sjeng, the engine they play against, is its own package.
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
install(TARGETS engine-match RUNTIME DESTINATION bin)

# sjeng's settings and opening book, which a game copies to the engine's
# working directory.
install(FILES
    ${PROJECT_SOURCE_DIR}/Resources/sjeng/sjeng.rc
    ${PROJECT_SOURCE_DIR}/Resources/sjeng/normal.opn
  DESTINATION share/swift-chess/sjeng)
