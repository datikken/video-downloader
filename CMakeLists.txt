cmake_minimum_required(VERSION 3.21)
project(video-downloader VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 Svg Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB video-downloader_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM video-downloader_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(video-downloader_core STATIC ${video-downloader_sources})
target_include_directories(video-downloader_core PUBLIC src)
target_link_libraries(video-downloader_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::Svg)
if(MSVC)
  target_compile_options(video-downloader_core PUBLIC /W4)
else()
  target_compile_options(video-downloader_core PUBLIC -Wall -Wextra)
endif()

add_executable(video-downloader src/main.cpp src/resources.qrc)
target_link_libraries(video-downloader PRIVATE video-downloader_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(video-downloader_tests tests/video-downloader_tests.cpp src/resources.qrc)
target_link_libraries(video-downloader_tests PRIVATE video-downloader_core Qt6::Test)
add_test(NAME video-downloader_tests COMMAND video-downloader_tests)
set_tests_properties(video-downloader_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

include(GNUInstallDirs)
install(TARGETS video-downloader RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/video-downloader)

if(WIN32)
  set(VIDEO_DOWNLOADER_WINDOWS_RUNTIME_DIR "" CACHE PATH "Directory populated by windeployqt")
  set(VIDEO_DOWNLOADER_YTDLP_EXECUTABLE "" CACHE FILEPATH "Bundled Windows yt-dlp executable")
  set(VIDEO_DOWNLOADER_FFMPEG_EXECUTABLE "" CACHE FILEPATH "Bundled Windows FFmpeg executable")
  set(VIDEO_DOWNLOADER_THIRD_PARTY_LICENSE_DIR "" CACHE PATH "Bundled third-party license files")

  if(VIDEO_DOWNLOADER_WINDOWS_RUNTIME_DIR)
    install(DIRECTORY "${VIDEO_DOWNLOADER_WINDOWS_RUNTIME_DIR}/"
      DESTINATION ${CMAKE_INSTALL_BINDIR}
      PATTERN "video-downloader.exe" EXCLUDE)
  endif()
  if(VIDEO_DOWNLOADER_YTDLP_EXECUTABLE)
    install(FILES "${VIDEO_DOWNLOADER_YTDLP_EXECUTABLE}" DESTINATION ${CMAKE_INSTALL_BINDIR})
  endif()
  if(VIDEO_DOWNLOADER_FFMPEG_EXECUTABLE)
    install(FILES "${VIDEO_DOWNLOADER_FFMPEG_EXECUTABLE}" DESTINATION ${CMAKE_INSTALL_BINDIR})
  endif()
  if(VIDEO_DOWNLOADER_THIRD_PARTY_LICENSE_DIR)
    install(DIRECTORY "${VIDEO_DOWNLOADER_THIRD_PARTY_LICENSE_DIR}/"
      DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/video-downloader)
  endif()

  set(CPACK_GENERATOR NSIS)
  set(CPACK_PACKAGE_VENDOR "datikken")
  set(CPACK_PACKAGE_INSTALL_DIRECTORY "Video Downloader")
  set(CPACK_PACKAGE_EXECUTABLES "video-downloader" "Video Downloader")
  set(CPACK_NSIS_DISPLAY_NAME "Video Downloader")
  set(CPACK_NSIS_ENABLE_UNINSTALL_BEFORE_INSTALL ON)
  set(CPACK_NSIS_MODIFY_PATH OFF)
  set(CPACK_RESOURCE_FILE_LICENSE "${CMAKE_SOURCE_DIR}/LICENSE")
  include(CPack)
else()
  install(FILES share/video-downloader.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
  install(FILES share/video-downloader.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
endif()
