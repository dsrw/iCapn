cmake_minimum_required(VERSION 3.13)

include(pico_sdk_import.cmake)

project(probe C CXX ASM)

pico_sdk_init()

set(Imports imports.cmake)

if(EXISTS "../${Imports}")

  file(GLOB NimSources build/nimcache/*.c)
  set_source_files_properties(${NimSources} PROPERTIES COMPILE_OPTIONS "-w")

  add_executable(probe ${NimSources}
    ${CMAKE_CURRENT_LIST_DIR}/led_scan.c
    ${CMAKE_CURRENT_LIST_DIR}/st7789.c)

  # WS2812 PIO program (used by the LED-pin probe; harmless for others).
  pico_generate_pio_header(probe ${CMAKE_CURRENT_LIST_DIR}/ws2812.pio)

  # This dir holds nimbase.h (via imports.cmake include path) + led_scan.h.
  target_include_directories(probe PUBLIC ${CMAKE_CURRENT_LIST_DIR})

  include(${Imports})
  link_imported_libs(probe)

  # Use the SDK's built-in stdio over USB-CDC (no custom descriptors needed).
  pico_enable_stdio_usb(probe 1)
  pico_enable_stdio_uart(probe 0)

  pico_add_extra_outputs(probe)
  pico_set_program_url(probe 1)

endif()
