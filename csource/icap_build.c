// The firmware's identity, where the editor can find it: "ICAPBLD1", the build
// id (little-endian) and the version. icap_build.h is written by build_pico.sh
// (a hash of what the image is built from), so two builds of the same source
// carry the same id and the editor can tell whether a pedal runs the firmware
// it carries (SYSEX.md: INFO).
#include "icap_build.h"

__attribute__((used, aligned(4)))
const unsigned char icap_build_tag[16] = {
  'I', 'C', 'A', 'P', 'B', 'L', 'D', '1',
  (ICAP_BUILD_ID) & 0xff, ((ICAP_BUILD_ID) >> 8) & 0xff,
  ((ICAP_BUILD_ID) >> 16) & 0xff, ((ICAP_BUILD_ID) >> 24) & 0xff,
  ICAP_VERSION_MAJOR, ICAP_VERSION_MINOR, ICAP_VERSION_PATCH, 0,
};
