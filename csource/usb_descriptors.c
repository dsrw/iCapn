// iCap'n USB descriptors (SPEC §0, §4a, §5).
//
// Composite full-speed device: a CDC ACM interface (debug serial) + one USB-MIDI
// streaming interface of two ports (cables): cable 0 the main one, what a host
// DAW (Loopy Pro, etc.) and the editor see as the iCap'n MIDI port; cable 1
// "iCap'n Controllers", the traffic of the controllers the rig plays, apart
// (CONTROLLERS.md, "Where it goes"). Each port an embedded jack in and out,
// named by its jack's string.
//
// IDENTITY (SPEC §4a CALL — "No USB VID/PID/name spoofing"): we do NOT imitate
// any other product. VID/PID here are the generic TinyUSB example values and
// MUST be replaced with real allocated IDs before any public release; the
// product string is our own name, "iCap'n". The user selects "MPK Mini 2" as
// the *device type* in their software for pad colors — we never present as one.

#include "tusb.h"

// ---------------------------------------------------------------------------
// Device descriptor
// ---------------------------------------------------------------------------

// Generic placeholder IDs (TinyUSB examples). TODO: replace with allocated IDs.
// The product ID changes when the ports change: macOS and iOS keep a USB MIDI device's ports by
// its IDs, so the same IDs with a second port showed only the first (FIRMWARE-CHANGES 122).
#define ICAP_USB_VID 0xCAFE
#define ICAP_USB_PID 0x4D4B // 'M' 'K': two ports named "iCap'n" and "iCap'n Controllers" (0x4D4A had
                            // them as "iCap'n MIDI Controller" and "… iCap'n Controllers"; 0x4D49, one port)
#define ICAP_USB_BCD 0x0102

tusb_desc_device_t const desc_device = {
    .bLength            = sizeof(tusb_desc_device_t),
    .bDescriptorType    = TUSB_DESC_DEVICE,
    .bcdUSB             = 0x0200,
    // Composite device: defer class to the interface association descriptors.
    .bDeviceClass       = TUSB_CLASS_MISC,
    .bDeviceSubClass    = MISC_SUBCLASS_COMMON,
    .bDeviceProtocol    = MISC_PROTOCOL_IAD,
    .bMaxPacketSize0    = CFG_TUD_ENDPOINT0_SIZE,
    .idVendor           = ICAP_USB_VID,
    .idProduct          = ICAP_USB_PID,
    .bcdDevice          = ICAP_USB_BCD,
    .iManufacturer      = 0x01,
    .iProduct           = 0x02,
    .iSerialNumber      = 0x03,
    .bNumConfigurations = 0x01,
};

uint8_t const *tud_descriptor_device_cb(void) {
    return (uint8_t const *)&desc_device;
}

// ---------------------------------------------------------------------------
// Configuration descriptor
// ---------------------------------------------------------------------------

enum {
    ITF_NUM_CDC = 0,
    ITF_NUM_CDC_DATA,
    ITF_NUM_MIDI,
    ITF_NUM_MIDI_STREAMING,
    ITF_NUM_TOTAL
};

#define EPNUM_CDC_NOTIF 0x81
#define EPNUM_CDC_OUT   0x02
#define EPNUM_CDC_IN    0x82
#define EPNUM_MIDI_OUT  0x03
#define EPNUM_MIDI_IN   0x83

// The MIDI interface by hand: TUD_MIDI_DESCRIPTOR has one cable.
#define MIDI_CABLES 2
#define MIDI_DESC_LEN \
    (TUD_MIDI_DESC_HEAD_LEN + MIDI_CABLES * TUD_MIDI_DESC_JACK_LEN + 2 * TUD_MIDI_DESC_EP_LEN(MIDI_CABLES))

#define CONFIG_TOTAL_LEN \
    (TUD_CONFIG_DESC_LEN + TUD_CDC_DESC_LEN + MIDI_DESC_LEN)

enum { STRID_JACK_MAIN = 6, STRID_JACK_CONTROLLERS = 7 };

uint8_t const desc_fs_configuration[] = {
    // Config number, interface count, string index, total length, attributes, power (mA)
    TUD_CONFIG_DESCRIPTOR(1, ITF_NUM_TOTAL, 0, CONFIG_TOTAL_LEN, 0x00, 100),

    // CDC: interface number, string index, notification EP + size, data EPs + size
    TUD_CDC_DESCRIPTOR(ITF_NUM_CDC, 4, EPNUM_CDC_NOTIF, 8, EPNUM_CDC_OUT, EPNUM_CDC_IN, 64),

    // MIDI: interface number, string index, cables; each cable's jacks (by its
    // jacks' 1-based number) and name; the endpoints, the jacks in cable order.
    TUD_MIDI_DESC_HEAD(ITF_NUM_MIDI, 5, MIDI_CABLES),
    TUD_MIDI_DESC_JACK_DESC(1, STRID_JACK_MAIN),
    TUD_MIDI_DESC_JACK_DESC(2, STRID_JACK_CONTROLLERS),
    TUD_MIDI_DESC_EP(EPNUM_MIDI_OUT, 64, MIDI_CABLES),
    TUD_MIDI_JACKID_IN_EMB(1), TUD_MIDI_JACKID_IN_EMB(2),
    TUD_MIDI_DESC_EP(EPNUM_MIDI_IN, 64, MIDI_CABLES),
    TUD_MIDI_JACKID_OUT_EMB(1), TUD_MIDI_JACKID_OUT_EMB(2),
};

uint8_t const *tud_descriptor_configuration_cb(uint8_t index) {
    (void)index;
    return desc_fs_configuration;
}

// ---------------------------------------------------------------------------
// String descriptors
// ---------------------------------------------------------------------------

enum { STRID_LANGID = 0, STRID_MANUFACTURER, STRID_PRODUCT, STRID_SERIAL };

char const *string_desc_arr[] = {
    (const char[]){0x09, 0x04}, // 0: supported language = English (0x0409)
    "iCap'n",                   // 1: Manufacturer
    "iCap'n",                   // 2: Product
    NULL,                       // 3: Serial, filled from the chip ID at runtime
    "iCap'n Serial",            // 4: CDC interface
    "iCap'n MIDI",              // 5: MIDI interface
    "iCap'n",                   // 6: cable 0's jacks: the main port, named as the product ("iCap'n")
    "Controllers",              // 7: cable 1's: the controllers' (CONTROLLERS.md), "iCap'n Controllers" beside the product
};

static uint16_t _desc_str[32 + 1];

// Build a unique serial from the chip's id (the RP2040's flash ID, the ESP32's MAC) so multiple units
// enumerate distinctly. Falls back to a constant if unavailable.
static uint8_t board_serial_hex(char *out, uint8_t max_chars);

uint16_t const *tud_descriptor_string_cb(uint8_t index, uint16_t langid) {
    (void)langid;
    size_t chr_count;

    switch (index) {
    case STRID_LANGID:
        memcpy(&_desc_str[1], string_desc_arr[0], 2);
        chr_count = 1;
        break;

    case STRID_SERIAL: {
        char serial[17];
        chr_count = board_serial_hex(serial, sizeof(serial) - 1);
        for (size_t i = 0; i < chr_count; i++)
            _desc_str[1 + i] = serial[i];
        break;
    }

    default: {
        if (index >= sizeof(string_desc_arr) / sizeof(string_desc_arr[0]))
            return NULL;
        const char *str = string_desc_arr[index];
        if (str == NULL) return NULL;

        chr_count = strlen(str);
        size_t const max_count = sizeof(_desc_str) / sizeof(_desc_str[0]) - 1;
        if (chr_count > max_count) chr_count = max_count;

        for (size_t i = 0; i < chr_count; i++)
            _desc_str[1 + i] = str[i];
        break;
    }
    }

    // First byte: length (bytes), second: string type.
    _desc_str[0] = (uint16_t)((TUSB_DESC_STRING << 8) | (2 * chr_count + 2));
    return _desc_str;
}

// ---------------------------------------------------------------------------
// Serial from the unique board id: the RP2040's flash ID, or on the ESP32-S3
// (esp32/, which builds this file too) its factory MAC.
// ---------------------------------------------------------------------------
#if defined(ESP_PLATFORM)
#include "esp_mac.h"

static uint8_t board_serial_hex(char *out, uint8_t max_chars) {
    uint8_t id[6] = {0};
    esp_efuse_mac_get_default(id);
    static const char hx[] = "0123456789ABCDEF";
    uint8_t n = 0;
    for (uint8_t i = 0; i < sizeof id && n + 2 <= max_chars; i++) {
        out[n++] = hx[(id[i] >> 4) & 0xF];
        out[n++] = hx[id[i] & 0xF];
    }
    out[n] = 0;
    return n;
}
#else
#include "pico/unique_id.h"

static uint8_t board_serial_hex(char *out, uint8_t max_chars) {
    pico_unique_board_id_t id;
    pico_get_unique_board_id(&id);
    static const char hx[] = "0123456789ABCDEF";
    uint8_t n = 0;
    for (uint8_t i = 0; i < PICO_UNIQUE_BOARD_ID_SIZE_BYTES && n + 2 <= max_chars; i++) {
        out[n++] = hx[(id.id[i] >> 4) & 0xF];
        out[n++] = hx[id.id[i] & 0xF];
    }
    out[n] = 0;
    return n;
}
#endif
