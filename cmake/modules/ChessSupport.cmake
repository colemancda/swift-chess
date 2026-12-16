# Where the chess libraries install, and how their modules are added.

# The Swift resource directory's name for the system: `linux`.
if(NOT SWIFT_SYSTEM_NAME)
  string(TOLOWER "${CMAKE_SYSTEM_NAME}" SWIFT_SYSTEM_NAME)
endif()

# The directory of the resource directory that holds modules for the
# target's architecture. When cross compiling, set this (or
# CMAKE_SYSTEM_PROCESSOR) to the target's.
if(NOT SWIFT_SYSTEM_ARCH)
  set(SWIFT_SYSTEM_ARCH "${CMAKE_SYSTEM_PROCESSOR}")
endif()

set(CHESS_INSTALL_LIBDIR "lib/swift/${SWIFT_SYSTEM_NAME}" CACHE STRING
  "Where libraries install, under the prefix")
set(CHESS_INSTALL_SWIFTMODULEDIR "${CHESS_INSTALL_LIBDIR}/${SWIFT_SYSTEM_ARCH}" CACHE STRING
  "Where Swift modules install, under the prefix")

# The app bundle (AppRuntime's BundleFormat.md), which holds the libraries,
# engine-match, sjeng and sjeng's files, as the system's apps are installed.
# Without it, the libraries install where the compiler finds them, for other
# programs to link.
option(CHESS_APP_BUNDLE "Install everything in one app bundle" ON)
set(CHESS_BUNDLE_ID "com.colemancda.chess" CACHE STRING "The app bundle's ID")
set(CHESS_INSTALL_BUNDLEDIR "lib/linux-app" CACHE STRING
  "Where app bundles install, under the prefix")
set(CHESS_BUNDLE_DIR "${CHESS_INSTALL_BUNDLEDIR}/${CHESS_BUNDLE_ID}.app")

# The bundle's architecture identifier (BundleFormat.md §3.1), from the
# target's processor.
if(CHESS_APP_BUNDLE AND NOT CHESS_BUNDLE_ARCH)
  set(processor "${SWIFT_SYSTEM_ARCH}")
  if(NOT processor)
    set(processor "${CMAKE_SYSTEM_PROCESSOR}")
  endif()
  if(processor MATCHES "^(aarch64|arm64)$")
    set(CHESS_BUNDLE_ARCH arm64)
  elseif(processor MATCHES "^(x86_64|amd64)$")
    set(CHESS_BUNDLE_ARCH x86_64)
  elseif(processor MATCHES "^i[3-6]86$")
    set(CHESS_BUNDLE_ARCH i386)
  elseif(processor MATCHES "^armv([5-7])")
    set(CHESS_BUNDLE_ARCH armv${CMAKE_MATCH_1})
  elseif(processor MATCHES "^(powerpc|ppc)$")
    set(CHESS_BUNDLE_ARCH ppc)
  else()
    message(FATAL_ERROR "No bundle architecture for ${processor}: set CHESS_BUNDLE_ARCH")
  endif()
endif()

# Adds one of the chess libraries, named for its module, from the Swift
# sources in Sources/<name>.
#
#   chess_add_library(<name>)
function(chess_add_library name)
  file(GLOB_RECURSE sources CONFIGURE_DEPENDS
    ${PROJECT_SOURCE_DIR}/Sources/${name}/*.swift)
  add_library(${name} ${sources})

  set_target_properties(${name} PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES ${CMAKE_Swift_MODULE_DIRECTORY})

  if(CHESS_APP_BUNDLE)
    # In the bundle's lib/<arch>, where they find each other.
    set_target_properties(${name} PROPERTIES
      BUILD_WITH_INSTALL_RPATH ON
      INSTALL_RPATH "\$ORIGIN")
    install(TARGETS ${name}
      LIBRARY DESTINATION ${CHESS_BUNDLE_DIR}/lib/${CHESS_BUNDLE_ARCH})
    return()
  endif()
  install(TARGETS ${name}
    ARCHIVE DESTINATION ${CHESS_INSTALL_LIBDIR}
    LIBRARY DESTINATION ${CHESS_INSTALL_LIBDIR}
    RUNTIME DESTINATION bin)
  install(FILES
      ${CMAKE_Swift_MODULE_DIRECTORY}/${name}.swiftmodule
      ${CMAKE_Swift_MODULE_DIRECTORY}/${name}.swiftdoc
    DESTINATION ${CHESS_INSTALL_SWIFTMODULEDIR}
    OPTIONAL)
endfunction()
