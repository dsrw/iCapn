/* The pedal has no stderr: Nim's runtime (system.nim.c, compiled with fwrite and fflush
 * renamed to these, csource/CMakeLists.txt) writes its panic messages and echoes here, and
 * they go nowhere. Without them newlib's stdio (FILE, its buffers, printf's formatting) is
 * linked in for nothing: 7.7 KB. Use no printf-family call in the firmware's C for the same
 * reason (icap_midi_host.c formats its one string by hand). */
#include <stddef.h>
#include <stdio.h>

size_t icap_fwrite(const void* p, size_t size, size_t n, FILE* f) {
  (void)p; (void)size; (void)f;
  return n;
}

int icap_fflush(FILE* f) {
  (void)f;
  return 0;
}
