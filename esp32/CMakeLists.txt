# iCap'n on the ESP32-S3: the ESP-IDF project (ESP32-S3.md). Built by
# ../build_esp32.sh, which first compiles the Nim firmware to C (into
# build/nimcache) and writes build/icap_build.h; main/CMakeLists.txt takes both.
cmake_minimum_required(VERSION 3.16)

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
project(icaptain_esp32)
