cmake_minimum_required(VERSION 3.21)
project(video-downloader LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB video-downloader_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM video-downloader_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(video-downloader_core STATIC ${video-downloader_sources})
target_include_directories(video-downloader_core PUBLIC src)
target_link_libraries(video-downloader_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(video-downloader_core PUBLIC -Wall -Wextra)

add_executable(video-downloader src/main.cpp src/resources.qrc)
target_link_libraries(video-downloader PRIVATE video-downloader_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(video-downloader_tests tests/video-downloader_tests.cpp src/resources.qrc)
target_link_libraries(video-downloader_tests PRIVATE video-downloader_core Qt6::Test)
add_test(NAME video-downloader_tests COMMAND video-downloader_tests)
set_tests_properties(video-downloader_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS video-downloader RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/video-downloader.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/video-downloader.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/video-downloader)
