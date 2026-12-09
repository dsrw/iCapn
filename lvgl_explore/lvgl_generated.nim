
{.warning[UnusedImport]: off.}
{.hint[XDeclaredButNotUsed]: off.}
from std / macros import hint, warning, newLit, getSize

from std / os import parentDir

when not declared(ownSizeOf):
  macro ownSizeof(x: typed): untyped =
    newLit(x.getSize)

when not declared(LV_RES_INV):
  const
    LV_RES_INV* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_RES_INV" & " already exists, not redeclaring")
when not declared(LV_RES_OK):
  const
    LV_RES_OK* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_RES_OK" & " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BULLET):
  const
    internal_LV_STR_SYMBOL_BULLET* = cuint(0)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BULLET" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_AUDIO):
  const
    internal_LV_STR_SYMBOL_AUDIO* = cuint(1)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_AUDIO" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_VIDEO):
  const
    internal_LV_STR_SYMBOL_VIDEO* = cuint(2)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_VIDEO" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_LIST):
  const
    internal_LV_STR_SYMBOL_LIST* = cuint(3)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_LIST" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_OK):
  const
    internal_LV_STR_SYMBOL_OK* = cuint(4)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_OK" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_CLOSE):
  const
    internal_LV_STR_SYMBOL_CLOSE* = cuint(5)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_CLOSE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_POWER):
  const
    internal_LV_STR_SYMBOL_POWER* = cuint(6)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_POWER" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_SETTINGS):
  const
    internal_LV_STR_SYMBOL_SETTINGS* = cuint(7)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_SETTINGS" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_HOME):
  const
    internal_LV_STR_SYMBOL_HOME* = cuint(8)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_HOME" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_DOWNLOAD):
  const
    internal_LV_STR_SYMBOL_DOWNLOAD* = cuint(9)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_DOWNLOAD" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_DRIVE):
  const
    internal_LV_STR_SYMBOL_DRIVE* = cuint(10)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_DRIVE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_REFRESH):
  const
    internal_LV_STR_SYMBOL_REFRESH* = cuint(11)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_REFRESH" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_MUTE):
  const
    internal_LV_STR_SYMBOL_MUTE* = cuint(12)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_MUTE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_VOLUME_MID):
  const
    internal_LV_STR_SYMBOL_VOLUME_MID* = cuint(13)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_VOLUME_MID" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_VOLUME_MAX):
  const
    internal_LV_STR_SYMBOL_VOLUME_MAX* = cuint(14)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_VOLUME_MAX" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_IMAGE):
  const
    internal_LV_STR_SYMBOL_IMAGE* = cuint(15)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_IMAGE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_TINT):
  const
    internal_LV_STR_SYMBOL_TINT* = cuint(16)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_TINT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_PREV):
  const
    internal_LV_STR_SYMBOL_PREV* = cuint(17)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_PREV" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_PLAY):
  const
    internal_LV_STR_SYMBOL_PLAY* = cuint(18)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_PLAY" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_PAUSE):
  const
    internal_LV_STR_SYMBOL_PAUSE* = cuint(19)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_PAUSE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_STOP):
  const
    internal_LV_STR_SYMBOL_STOP* = cuint(20)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_STOP" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_NEXT):
  const
    internal_LV_STR_SYMBOL_NEXT* = cuint(21)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_NEXT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_EJECT):
  const
    internal_LV_STR_SYMBOL_EJECT* = cuint(22)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_EJECT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_LEFT):
  const
    internal_LV_STR_SYMBOL_LEFT* = cuint(23)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_LEFT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_RIGHT):
  const
    internal_LV_STR_SYMBOL_RIGHT* = cuint(24)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_RIGHT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_PLUS):
  const
    internal_LV_STR_SYMBOL_PLUS* = cuint(25)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_PLUS" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_MINUS):
  const
    internal_LV_STR_SYMBOL_MINUS* = cuint(26)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_MINUS" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_EYE_OPEN):
  const
    internal_LV_STR_SYMBOL_EYE_OPEN* = cuint(27)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_EYE_OPEN" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_EYE_CLOSE):
  const
    internal_LV_STR_SYMBOL_EYE_CLOSE* = cuint(28)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_EYE_CLOSE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_WARNING):
  const
    internal_LV_STR_SYMBOL_WARNING* = cuint(29)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_WARNING" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_SHUFFLE):
  const
    internal_LV_STR_SYMBOL_SHUFFLE* = cuint(30)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_SHUFFLE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_UP):
  const
    internal_LV_STR_SYMBOL_UP* = cuint(31)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_UP" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_DOWN):
  const
    internal_LV_STR_SYMBOL_DOWN* = cuint(32)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_DOWN" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_LOOP):
  const
    internal_LV_STR_SYMBOL_LOOP* = cuint(33)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_LOOP" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_DIRECTORY):
  const
    internal_LV_STR_SYMBOL_DIRECTORY* = cuint(34)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_DIRECTORY" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_UPLOAD):
  const
    internal_LV_STR_SYMBOL_UPLOAD* = cuint(35)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_UPLOAD" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_CALL):
  const
    internal_LV_STR_SYMBOL_CALL* = cuint(36)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_CALL" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_CUT):
  const
    internal_LV_STR_SYMBOL_CUT* = cuint(37)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_CUT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_COPY):
  const
    internal_LV_STR_SYMBOL_COPY* = cuint(38)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_COPY" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_SAVE):
  const
    internal_LV_STR_SYMBOL_SAVE* = cuint(39)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_SAVE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BARS):
  const
    internal_LV_STR_SYMBOL_BARS* = cuint(40)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BARS" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_ENVELOPE):
  const
    internal_LV_STR_SYMBOL_ENVELOPE* = cuint(41)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_ENVELOPE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_CHARGE):
  const
    internal_LV_STR_SYMBOL_CHARGE* = cuint(42)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_CHARGE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_PASTE):
  const
    internal_LV_STR_SYMBOL_PASTE* = cuint(43)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_PASTE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BELL):
  const
    internal_LV_STR_SYMBOL_BELL* = cuint(44)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BELL" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_KEYBOARD):
  const
    internal_LV_STR_SYMBOL_KEYBOARD* = cuint(45)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_KEYBOARD" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_GPS):
  const
    internal_LV_STR_SYMBOL_GPS* = cuint(46)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_GPS" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_FILE):
  const
    internal_LV_STR_SYMBOL_FILE* = cuint(47)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_FILE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_WIFI):
  const
    internal_LV_STR_SYMBOL_WIFI* = cuint(48)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_WIFI" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BATTERY_FULL):
  const
    internal_LV_STR_SYMBOL_BATTERY_FULL* = cuint(49)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BATTERY_FULL" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BATTERY_3):
  const
    internal_LV_STR_SYMBOL_BATTERY_3* = cuint(50)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BATTERY_3" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BATTERY_2):
  const
    internal_LV_STR_SYMBOL_BATTERY_2* = cuint(51)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BATTERY_2" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BATTERY_1):
  const
    internal_LV_STR_SYMBOL_BATTERY_1* = cuint(52)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BATTERY_1" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BATTERY_EMPTY):
  const
    internal_LV_STR_SYMBOL_BATTERY_EMPTY* = cuint(53)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BATTERY_EMPTY" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_USB):
  const
    internal_LV_STR_SYMBOL_USB* = cuint(54)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_USB" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BLUETOOTH):
  const
    internal_LV_STR_SYMBOL_BLUETOOTH* = cuint(55)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BLUETOOTH" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_TRASH):
  const
    internal_LV_STR_SYMBOL_TRASH* = cuint(56)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_TRASH" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_EDIT):
  const
    internal_LV_STR_SYMBOL_EDIT* = cuint(57)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_EDIT" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_BACKSPACE):
  const
    internal_LV_STR_SYMBOL_BACKSPACE* = cuint(58)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_BACKSPACE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_SD_CARD):
  const
    internal_LV_STR_SYMBOL_SD_CARD* = cuint(59)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_SD_CARD" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_NEW_LINE):
  const
    internal_LV_STR_SYMBOL_NEW_LINE* = cuint(60)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_NEW_LINE" &
        " already exists, not redeclaring")
when not declared(internal_LV_STR_SYMBOL_DUMMY):
  const
    internal_LV_STR_SYMBOL_DUMMY* = cuint(61)
else:
  static :
    hint("Declaration of " & "internal_LV_STR_SYMBOL_DUMMY" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_DEFAULT):
  const
    LV_ALIGN_DEFAULT* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_DEFAULT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_TOP_LEFT):
  const
    LV_ALIGN_TOP_LEFT* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_TOP_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_TOP_MID):
  const
    LV_ALIGN_TOP_MID* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_TOP_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_TOP_RIGHT):
  const
    LV_ALIGN_TOP_RIGHT* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_TOP_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_BOTTOM_LEFT):
  const
    LV_ALIGN_BOTTOM_LEFT* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_BOTTOM_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_BOTTOM_MID):
  const
    LV_ALIGN_BOTTOM_MID* = cuint(5)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_BOTTOM_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_BOTTOM_RIGHT):
  const
    LV_ALIGN_BOTTOM_RIGHT* = cuint(6)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_BOTTOM_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_LEFT_MID):
  const
    LV_ALIGN_LEFT_MID* = cuint(7)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_LEFT_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_RIGHT_MID):
  const
    LV_ALIGN_RIGHT_MID* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_RIGHT_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_CENTER):
  const
    LV_ALIGN_CENTER* = cuint(9)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_CENTER" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_TOP_LEFT):
  const
    LV_ALIGN_OUT_TOP_LEFT* = cuint(10)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_TOP_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_TOP_MID):
  const
    LV_ALIGN_OUT_TOP_MID* = cuint(11)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_TOP_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_TOP_RIGHT):
  const
    LV_ALIGN_OUT_TOP_RIGHT* = cuint(12)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_TOP_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_BOTTOM_LEFT):
  const
    LV_ALIGN_OUT_BOTTOM_LEFT* = cuint(13)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_BOTTOM_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_BOTTOM_MID):
  const
    LV_ALIGN_OUT_BOTTOM_MID* = cuint(14)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_BOTTOM_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_BOTTOM_RIGHT):
  const
    LV_ALIGN_OUT_BOTTOM_RIGHT* = cuint(15)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_BOTTOM_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_LEFT_TOP):
  const
    LV_ALIGN_OUT_LEFT_TOP* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_LEFT_TOP" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_LEFT_MID):
  const
    LV_ALIGN_OUT_LEFT_MID* = cuint(17)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_LEFT_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_LEFT_BOTTOM):
  const
    LV_ALIGN_OUT_LEFT_BOTTOM* = cuint(18)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_LEFT_BOTTOM" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_RIGHT_TOP):
  const
    LV_ALIGN_OUT_RIGHT_TOP* = cuint(19)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_RIGHT_TOP" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_RIGHT_MID):
  const
    LV_ALIGN_OUT_RIGHT_MID* = cuint(20)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_RIGHT_MID" &
        " already exists, not redeclaring")
when not declared(LV_ALIGN_OUT_RIGHT_BOTTOM):
  const
    LV_ALIGN_OUT_RIGHT_BOTTOM* = cuint(21)
else:
  static :
    hint("Declaration of " & "LV_ALIGN_OUT_RIGHT_BOTTOM" &
        " already exists, not redeclaring")
when not declared(LV_DIR_NONE):
  const
    LV_DIR_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_DIR_NONE" & " already exists, not redeclaring")
when not declared(LV_DIR_LEFT):
  const
    LV_DIR_LEFT* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_DIR_LEFT" & " already exists, not redeclaring")
when not declared(LV_DIR_RIGHT):
  const
    LV_DIR_RIGHT* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_DIR_RIGHT" & " already exists, not redeclaring")
when not declared(LV_DIR_TOP):
  const
    LV_DIR_TOP* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_DIR_TOP" & " already exists, not redeclaring")
when not declared(LV_DIR_BOTTOM):
  const
    LV_DIR_BOTTOM* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_DIR_BOTTOM" &
        " already exists, not redeclaring")
when not declared(LV_DIR_HOR):
  const
    LV_DIR_HOR* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_DIR_HOR" & " already exists, not redeclaring")
when not declared(LV_DIR_VER):
  const
    LV_DIR_VER* = cuint(12)
else:
  static :
    hint("Declaration of " & "LV_DIR_VER" & " already exists, not redeclaring")
when not declared(LV_DIR_ALL):
  const
    LV_DIR_ALL* = cuint(15)
else:
  static :
    hint("Declaration of " & "LV_DIR_ALL" & " already exists, not redeclaring")
when not declared(LV_FONT_SUBPX_NONE):
  const
    LV_FONT_SUBPX_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_FONT_SUBPX_NONE" &
        " already exists, not redeclaring")
when not declared(LV_FONT_SUBPX_HOR):
  const
    LV_FONT_SUBPX_HOR* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_FONT_SUBPX_HOR" &
        " already exists, not redeclaring")
when not declared(LV_FONT_SUBPX_VER):
  const
    LV_FONT_SUBPX_VER* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_FONT_SUBPX_VER" &
        " already exists, not redeclaring")
when not declared(LV_FONT_SUBPX_BOTH):
  const
    LV_FONT_SUBPX_BOTH* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_FONT_SUBPX_BOTH" &
        " already exists, not redeclaring")
when not declared(LV_OPA_TRANSP):
  const
    LV_OPA_TRANSP* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_OPA_TRANSP" &
        " already exists, not redeclaring")
when not declared(LV_OPA_0):
  const
    LV_OPA_0* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_OPA_0" & " already exists, not redeclaring")
when not declared(LV_OPA_10):
  const
    LV_OPA_10* = cuint(25)
else:
  static :
    hint("Declaration of " & "LV_OPA_10" & " already exists, not redeclaring")
when not declared(LV_OPA_20):
  const
    LV_OPA_20* = cuint(51)
else:
  static :
    hint("Declaration of " & "LV_OPA_20" & " already exists, not redeclaring")
when not declared(LV_OPA_30):
  const
    LV_OPA_30* = cuint(76)
else:
  static :
    hint("Declaration of " & "LV_OPA_30" & " already exists, not redeclaring")
when not declared(LV_OPA_40):
  const
    LV_OPA_40* = cuint(102)
else:
  static :
    hint("Declaration of " & "LV_OPA_40" & " already exists, not redeclaring")
when not declared(LV_OPA_50):
  const
    LV_OPA_50* = cuint(127)
else:
  static :
    hint("Declaration of " & "LV_OPA_50" & " already exists, not redeclaring")
when not declared(LV_OPA_60):
  const
    LV_OPA_60* = cuint(153)
else:
  static :
    hint("Declaration of " & "LV_OPA_60" & " already exists, not redeclaring")
when not declared(LV_OPA_70):
  const
    LV_OPA_70* = cuint(178)
else:
  static :
    hint("Declaration of " & "LV_OPA_70" & " already exists, not redeclaring")
when not declared(LV_OPA_80):
  const
    LV_OPA_80* = cuint(204)
else:
  static :
    hint("Declaration of " & "LV_OPA_80" & " already exists, not redeclaring")
when not declared(LV_OPA_90):
  const
    LV_OPA_90* = cuint(229)
else:
  static :
    hint("Declaration of " & "LV_OPA_90" & " already exists, not redeclaring")
when not declared(LV_OPA_100):
  const
    LV_OPA_100* = cuint(255)
else:
  static :
    hint("Declaration of " & "LV_OPA_100" & " already exists, not redeclaring")
when not declared(LV_OPA_COVER):
  const
    LV_OPA_COVER* = cuint(255)
else:
  static :
    hint("Declaration of " & "LV_OPA_COVER" & " already exists, not redeclaring")
when not declared(LV_TEXT_FLAG_NONE):
  const
    LV_TEXT_FLAG_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_TEXT_FLAG_NONE" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_FLAG_RECOLOR):
  const
    LV_TEXT_FLAG_RECOLOR* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_TEXT_FLAG_RECOLOR" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_FLAG_EXPAND):
  const
    LV_TEXT_FLAG_EXPAND* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_TEXT_FLAG_EXPAND" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_FLAG_FIT):
  const
    LV_TEXT_FLAG_FIT* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_TEXT_FLAG_FIT" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_CMD_STATE_WAIT):
  const
    LV_TEXT_CMD_STATE_WAIT* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_TEXT_CMD_STATE_WAIT" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_CMD_STATE_PAR):
  const
    LV_TEXT_CMD_STATE_PAR* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_TEXT_CMD_STATE_PAR" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_CMD_STATE_IN):
  const
    LV_TEXT_CMD_STATE_IN* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_TEXT_CMD_STATE_IN" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_ALIGN_AUTO):
  const
    LV_TEXT_ALIGN_AUTO* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_TEXT_ALIGN_AUTO" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_ALIGN_LEFT):
  const
    LV_TEXT_ALIGN_LEFT* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_TEXT_ALIGN_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_ALIGN_CENTER):
  const
    LV_TEXT_ALIGN_CENTER* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_TEXT_ALIGN_CENTER" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_ALIGN_RIGHT):
  const
    LV_TEXT_ALIGN_RIGHT* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_TEXT_ALIGN_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_BASE_DIR_LTR):
  const
    LV_BASE_DIR_LTR* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_BASE_DIR_LTR" &
        " already exists, not redeclaring")
when not declared(LV_BASE_DIR_RTL):
  const
    LV_BASE_DIR_RTL* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_BASE_DIR_RTL" &
        " already exists, not redeclaring")
when not declared(LV_BASE_DIR_AUTO):
  const
    LV_BASE_DIR_AUTO* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_BASE_DIR_AUTO" &
        " already exists, not redeclaring")
when not declared(LV_BASE_DIR_NEUTRAL):
  const
    LV_BASE_DIR_NEUTRAL* = cuint(32)
else:
  static :
    hint("Declaration of " & "LV_BASE_DIR_NEUTRAL" &
        " already exists, not redeclaring")
when not declared(LV_BASE_DIR_WEAK):
  const
    LV_BASE_DIR_WEAK* = cuint(33)
else:
  static :
    hint("Declaration of " & "LV_BASE_DIR_WEAK" &
        " already exists, not redeclaring")
when not declared(LV_BLEND_MODE_NORMAL):
  const
    LV_BLEND_MODE_NORMAL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_BLEND_MODE_NORMAL" &
        " already exists, not redeclaring")
when not declared(LV_BLEND_MODE_ADDITIVE):
  const
    LV_BLEND_MODE_ADDITIVE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_BLEND_MODE_ADDITIVE" &
        " already exists, not redeclaring")
when not declared(LV_BLEND_MODE_SUBTRACTIVE):
  const
    LV_BLEND_MODE_SUBTRACTIVE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_BLEND_MODE_SUBTRACTIVE" &
        " already exists, not redeclaring")
when not declared(LV_BLEND_MODE_MULTIPLY):
  const
    LV_BLEND_MODE_MULTIPLY* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_BLEND_MODE_MULTIPLY" &
        " already exists, not redeclaring")
when not declared(LV_BLEND_MODE_REPLACE):
  const
    LV_BLEND_MODE_REPLACE* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_BLEND_MODE_REPLACE" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_DECOR_NONE):
  const
    LV_TEXT_DECOR_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_TEXT_DECOR_NONE" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_DECOR_UNDERLINE):
  const
    LV_TEXT_DECOR_UNDERLINE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_TEXT_DECOR_UNDERLINE" &
        " already exists, not redeclaring")
when not declared(LV_TEXT_DECOR_STRIKETHROUGH):
  const
    LV_TEXT_DECOR_STRIKETHROUGH* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_TEXT_DECOR_STRIKETHROUGH" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_NONE):
  const
    LV_BORDER_SIDE_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_NONE" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_BOTTOM):
  const
    LV_BORDER_SIDE_BOTTOM* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_BOTTOM" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_TOP):
  const
    LV_BORDER_SIDE_TOP* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_TOP" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_LEFT):
  const
    LV_BORDER_SIDE_LEFT* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_RIGHT):
  const
    LV_BORDER_SIDE_RIGHT* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_FULL):
  const
    LV_BORDER_SIDE_FULL* = cuint(15)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_FULL" &
        " already exists, not redeclaring")
when not declared(LV_BORDER_SIDE_INTERNAL):
  const
    LV_BORDER_SIDE_INTERNAL* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_BORDER_SIDE_INTERNAL" &
        " already exists, not redeclaring")
when not declared(LV_GRAD_DIR_NONE):
  const
    LV_GRAD_DIR_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_GRAD_DIR_NONE" &
        " already exists, not redeclaring")
when not declared(LV_GRAD_DIR_VER):
  const
    LV_GRAD_DIR_VER* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_GRAD_DIR_VER" &
        " already exists, not redeclaring")
when not declared(LV_GRAD_DIR_HOR):
  const
    LV_GRAD_DIR_HOR* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_GRAD_DIR_HOR" &
        " already exists, not redeclaring")
when not declared(LV_DITHER_NONE):
  const
    LV_DITHER_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_DITHER_NONE" &
        " already exists, not redeclaring")
when not declared(LV_DITHER_ORDERED):
  const
    LV_DITHER_ORDERED* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_DITHER_ORDERED" &
        " already exists, not redeclaring")
when not declared(LV_DITHER_ERR_DIFF):
  const
    LV_DITHER_ERR_DIFF* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_DITHER_ERR_DIFF" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_RES_NOT_FOUND):
  const
    LV_STYLE_RES_NOT_FOUND* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_STYLE_RES_NOT_FOUND" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_RES_FOUND):
  const
    LV_STYLE_RES_FOUND* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_STYLE_RES_FOUND" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_RES_INHERIT):
  const
    LV_STYLE_RES_INHERIT* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_STYLE_RES_INHERIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_UNKNOWN):
  const
    LV_IMG_CF_UNKNOWN* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_UNKNOWN" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RAW):
  const
    LV_IMG_CF_RAW* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RAW" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RAW_ALPHA):
  const
    LV_IMG_CF_RAW_ALPHA* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RAW_ALPHA" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RAW_CHROMA_KEYED):
  const
    LV_IMG_CF_RAW_CHROMA_KEYED* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RAW_CHROMA_KEYED" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_TRUE_COLOR):
  const
    LV_IMG_CF_TRUE_COLOR* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_TRUE_COLOR" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_TRUE_COLOR_ALPHA):
  const
    LV_IMG_CF_TRUE_COLOR_ALPHA* = cuint(5)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_TRUE_COLOR_ALPHA" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_TRUE_COLOR_CHROMA_KEYED):
  const
    LV_IMG_CF_TRUE_COLOR_CHROMA_KEYED* = cuint(6)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_TRUE_COLOR_CHROMA_KEYED" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_INDEXED_1BIT):
  const
    LV_IMG_CF_INDEXED_1BIT* = cuint(7)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_INDEXED_1BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_INDEXED_2BIT):
  const
    LV_IMG_CF_INDEXED_2BIT* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_INDEXED_2BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_INDEXED_4BIT):
  const
    LV_IMG_CF_INDEXED_4BIT* = cuint(9)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_INDEXED_4BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_INDEXED_8BIT):
  const
    LV_IMG_CF_INDEXED_8BIT* = cuint(10)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_INDEXED_8BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_ALPHA_1BIT):
  const
    LV_IMG_CF_ALPHA_1BIT* = cuint(11)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_ALPHA_1BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_ALPHA_2BIT):
  const
    LV_IMG_CF_ALPHA_2BIT* = cuint(12)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_ALPHA_2BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_ALPHA_4BIT):
  const
    LV_IMG_CF_ALPHA_4BIT* = cuint(13)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_ALPHA_4BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_ALPHA_8BIT):
  const
    LV_IMG_CF_ALPHA_8BIT* = cuint(14)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_ALPHA_8BIT" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RGB888):
  const
    LV_IMG_CF_RGB888* = cuint(15)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RGB888" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RGBA8888):
  const
    LV_IMG_CF_RGBA8888* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RGBA8888" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RGBX8888):
  const
    LV_IMG_CF_RGBX8888* = cuint(17)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RGBX8888" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RGB565):
  const
    LV_IMG_CF_RGB565* = cuint(18)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RGB565" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RGBA5658):
  const
    LV_IMG_CF_RGBA5658* = cuint(19)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RGBA5658" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RGB565A8):
  const
    LV_IMG_CF_RGB565A8* = cuint(20)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RGB565A8" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_15):
  const
    LV_IMG_CF_RESERVED_15* = cuint(21)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_15" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_16):
  const
    LV_IMG_CF_RESERVED_16* = cuint(22)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_16" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_17):
  const
    LV_IMG_CF_RESERVED_17* = cuint(23)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_17" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_18):
  const
    LV_IMG_CF_RESERVED_18* = cuint(24)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_18" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_19):
  const
    LV_IMG_CF_RESERVED_19* = cuint(25)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_19" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_20):
  const
    LV_IMG_CF_RESERVED_20* = cuint(26)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_20" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_21):
  const
    LV_IMG_CF_RESERVED_21* = cuint(27)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_21" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_22):
  const
    LV_IMG_CF_RESERVED_22* = cuint(28)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_22" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_RESERVED_23):
  const
    LV_IMG_CF_RESERVED_23* = cuint(29)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_RESERVED_23" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_0):
  const
    LV_IMG_CF_USER_ENCODED_0* = cuint(30)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_0" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_1):
  const
    LV_IMG_CF_USER_ENCODED_1* = cuint(31)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_1" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_2):
  const
    LV_IMG_CF_USER_ENCODED_2* = cuint(32)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_2" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_3):
  const
    LV_IMG_CF_USER_ENCODED_3* = cuint(33)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_3" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_4):
  const
    LV_IMG_CF_USER_ENCODED_4* = cuint(34)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_4" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_5):
  const
    LV_IMG_CF_USER_ENCODED_5* = cuint(35)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_5" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_6):
  const
    LV_IMG_CF_USER_ENCODED_6* = cuint(36)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_6" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CF_USER_ENCODED_7):
  const
    LV_IMG_CF_USER_ENCODED_7* = cuint(37)
else:
  static :
    hint("Declaration of " & "LV_IMG_CF_USER_ENCODED_7" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_OK):
  const
    LV_FS_RES_OK* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_OK" & " already exists, not redeclaring")
when not declared(LV_FS_RES_HW_ERR):
  const
    LV_FS_RES_HW_ERR* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_HW_ERR" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_FS_ERR):
  const
    LV_FS_RES_FS_ERR* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_FS_ERR" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_NOT_EX):
  const
    LV_FS_RES_NOT_EX* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_NOT_EX" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_FULL):
  const
    LV_FS_RES_FULL* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_FULL" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_LOCKED):
  const
    LV_FS_RES_LOCKED* = cuint(5)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_LOCKED" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_DENIED):
  const
    LV_FS_RES_DENIED* = cuint(6)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_DENIED" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_BUSY):
  const
    LV_FS_RES_BUSY* = cuint(7)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_BUSY" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_TOUT):
  const
    LV_FS_RES_TOUT* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_TOUT" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_NOT_IMP):
  const
    LV_FS_RES_NOT_IMP* = cuint(9)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_NOT_IMP" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_OUT_OF_MEM):
  const
    LV_FS_RES_OUT_OF_MEM* = cuint(10)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_OUT_OF_MEM" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_INV_PARAM):
  const
    LV_FS_RES_INV_PARAM* = cuint(11)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_INV_PARAM" &
        " already exists, not redeclaring")
when not declared(LV_FS_RES_UNKNOWN):
  const
    LV_FS_RES_UNKNOWN* = cuint(12)
else:
  static :
    hint("Declaration of " & "LV_FS_RES_UNKNOWN" &
        " already exists, not redeclaring")
when not declared(LV_FS_MODE_WR):
  const
    LV_FS_MODE_WR* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_FS_MODE_WR" &
        " already exists, not redeclaring")
when not declared(LV_FS_MODE_RD):
  const
    LV_FS_MODE_RD* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_FS_MODE_RD" &
        " already exists, not redeclaring")
when not declared(LV_IMG_SRC_VARIABLE):
  const
    LV_IMG_SRC_VARIABLE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_IMG_SRC_VARIABLE" &
        " already exists, not redeclaring")
when not declared(LV_IMG_SRC_FILE):
  const
    LV_IMG_SRC_FILE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_IMG_SRC_FILE" &
        " already exists, not redeclaring")
when not declared(LV_IMG_SRC_SYMBOL):
  const
    LV_IMG_SRC_SYMBOL* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_IMG_SRC_SYMBOL" &
        " already exists, not redeclaring")
when not declared(LV_IMG_SRC_UNKNOWN):
  const
    LV_IMG_SRC_UNKNOWN* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_IMG_SRC_UNKNOWN" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_RES_TRANSP):
  const
    LV_DRAW_MASK_RES_TRANSP* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_RES_TRANSP" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_RES_FULL_COVER):
  const
    LV_DRAW_MASK_RES_FULL_COVER* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_RES_FULL_COVER" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_RES_CHANGED):
  const
    LV_DRAW_MASK_RES_CHANGED* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_RES_CHANGED" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_RES_UNKNOWN):
  const
    LV_DRAW_MASK_RES_UNKNOWN* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_RES_UNKNOWN" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_TYPE_LINE):
  const
    LV_DRAW_MASK_TYPE_LINE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_TYPE_LINE" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_TYPE_ANGLE):
  const
    LV_DRAW_MASK_TYPE_ANGLE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_TYPE_ANGLE" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_TYPE_RADIUS):
  const
    LV_DRAW_MASK_TYPE_RADIUS* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_TYPE_RADIUS" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_TYPE_FADE):
  const
    LV_DRAW_MASK_TYPE_FADE* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_TYPE_FADE" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_TYPE_MAP):
  const
    LV_DRAW_MASK_TYPE_MAP* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_TYPE_MAP" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_TYPE_POLYGON):
  const
    LV_DRAW_MASK_TYPE_POLYGON* = cuint(5)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_TYPE_POLYGON" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_LINE_SIDE_LEFT):
  const
    LV_DRAW_MASK_LINE_SIDE_LEFT* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_LINE_SIDE_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_LINE_SIDE_RIGHT):
  const
    LV_DRAW_MASK_LINE_SIDE_RIGHT* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_LINE_SIDE_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_LINE_SIDE_TOP):
  const
    LV_DRAW_MASK_LINE_SIDE_TOP* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_LINE_SIDE_TOP" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_MASK_LINE_SIDE_BOTTOM):
  const
    LV_DRAW_MASK_LINE_SIDE_BOTTOM* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_DRAW_MASK_LINE_SIDE_BOTTOM" &
        " already exists, not redeclaring")
when not declared(LV_STATE_DEFAULT):
  const
    LV_STATE_DEFAULT* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_STATE_DEFAULT" &
        " already exists, not redeclaring")
when not declared(LV_STATE_CHECKED):
  const
    LV_STATE_CHECKED* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_STATE_CHECKED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_FOCUSED):
  const
    LV_STATE_FOCUSED* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_STATE_FOCUSED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_FOCUS_KEY):
  const
    LV_STATE_FOCUS_KEY* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_STATE_FOCUS_KEY" &
        " already exists, not redeclaring")
when not declared(LV_STATE_EDITED):
  const
    LV_STATE_EDITED* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_STATE_EDITED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_HOVERED):
  const
    LV_STATE_HOVERED* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_STATE_HOVERED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_PRESSED):
  const
    LV_STATE_PRESSED* = cuint(32)
else:
  static :
    hint("Declaration of " & "LV_STATE_PRESSED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_SCROLLED):
  const
    LV_STATE_SCROLLED* = cuint(64)
else:
  static :
    hint("Declaration of " & "LV_STATE_SCROLLED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_DISABLED):
  const
    LV_STATE_DISABLED* = cuint(128)
else:
  static :
    hint("Declaration of " & "LV_STATE_DISABLED" &
        " already exists, not redeclaring")
when not declared(LV_STATE_USER_1):
  const
    LV_STATE_USER_1* = cuint(4096)
else:
  static :
    hint("Declaration of " & "LV_STATE_USER_1" &
        " already exists, not redeclaring")
when not declared(LV_STATE_USER_2):
  const
    LV_STATE_USER_2* = cuint(8192)
else:
  static :
    hint("Declaration of " & "LV_STATE_USER_2" &
        " already exists, not redeclaring")
when not declared(LV_STATE_USER_3):
  const
    LV_STATE_USER_3* = cuint(16384)
else:
  static :
    hint("Declaration of " & "LV_STATE_USER_3" &
        " already exists, not redeclaring")
when not declared(LV_STATE_USER_4):
  const
    LV_STATE_USER_4* = cuint(32768)
else:
  static :
    hint("Declaration of " & "LV_STATE_USER_4" &
        " already exists, not redeclaring")
when not declared(LV_STATE_ANY):
  const
    LV_STATE_ANY* = cuint(65535)
else:
  static :
    hint("Declaration of " & "LV_STATE_ANY" & " already exists, not redeclaring")
when not declared(LV_PART_MAIN):
  const
    LV_PART_MAIN* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_PART_MAIN" & " already exists, not redeclaring")
when not declared(LV_PART_SCROLLBAR):
  const
    LV_PART_SCROLLBAR* = cuint(65536)
else:
  static :
    hint("Declaration of " & "LV_PART_SCROLLBAR" &
        " already exists, not redeclaring")
when not declared(LV_PART_INDICATOR):
  const
    LV_PART_INDICATOR* = cuint(131072)
else:
  static :
    hint("Declaration of " & "LV_PART_INDICATOR" &
        " already exists, not redeclaring")
when not declared(LV_PART_KNOB):
  const
    LV_PART_KNOB* = cuint(196608)
else:
  static :
    hint("Declaration of " & "LV_PART_KNOB" & " already exists, not redeclaring")
when not declared(LV_PART_SELECTED):
  const
    LV_PART_SELECTED* = cuint(262144)
else:
  static :
    hint("Declaration of " & "LV_PART_SELECTED" &
        " already exists, not redeclaring")
when not declared(LV_PART_ITEMS):
  const
    LV_PART_ITEMS* = cuint(327680)
else:
  static :
    hint("Declaration of " & "LV_PART_ITEMS" &
        " already exists, not redeclaring")
when not declared(LV_PART_TICKS):
  const
    LV_PART_TICKS* = cuint(393216)
else:
  static :
    hint("Declaration of " & "LV_PART_TICKS" &
        " already exists, not redeclaring")
when not declared(LV_PART_CURSOR):
  const
    LV_PART_CURSOR* = cuint(458752)
else:
  static :
    hint("Declaration of " & "LV_PART_CURSOR" &
        " already exists, not redeclaring")
when not declared(LV_PART_CUSTOM_FIRST):
  const
    LV_PART_CUSTOM_FIRST* = cuint(524288)
else:
  static :
    hint("Declaration of " & "LV_PART_CUSTOM_FIRST" &
        " already exists, not redeclaring")
when not declared(LV_PART_ANY):
  const
    LV_PART_ANY* = cuint(983040)
else:
  static :
    hint("Declaration of " & "LV_PART_ANY" & " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_HIDDEN):
  const
    LV_OBJ_FLAG_HIDDEN* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_HIDDEN" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_CLICKABLE):
  const
    LV_OBJ_FLAG_CLICKABLE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_CLICKABLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_CLICK_FOCUSABLE):
  const
    LV_OBJ_FLAG_CLICK_FOCUSABLE* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_CLICK_FOCUSABLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_CHECKABLE):
  const
    LV_OBJ_FLAG_CHECKABLE* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_CHECKABLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLLABLE):
  const
    LV_OBJ_FLAG_SCROLLABLE* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLLABLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_ELASTIC):
  const
    LV_OBJ_FLAG_SCROLL_ELASTIC* = cuint(32)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_ELASTIC" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_MOMENTUM):
  const
    LV_OBJ_FLAG_SCROLL_MOMENTUM* = cuint(64)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_MOMENTUM" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_ONE):
  const
    LV_OBJ_FLAG_SCROLL_ONE* = cuint(128)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_ONE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_CHAIN_HOR):
  const
    LV_OBJ_FLAG_SCROLL_CHAIN_HOR* = cuint(256)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_CHAIN_HOR" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_CHAIN_VER):
  const
    LV_OBJ_FLAG_SCROLL_CHAIN_VER* = cuint(512)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_CHAIN_VER" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_CHAIN):
  const
    LV_OBJ_FLAG_SCROLL_CHAIN* = cuint(768)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_CHAIN" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_ON_FOCUS):
  const
    LV_OBJ_FLAG_SCROLL_ON_FOCUS* = cuint(1024)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_ON_FOCUS" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SCROLL_WITH_ARROW):
  const
    LV_OBJ_FLAG_SCROLL_WITH_ARROW* = cuint(2048)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SCROLL_WITH_ARROW" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SNAPPABLE):
  const
    LV_OBJ_FLAG_SNAPPABLE* = cuint(4096)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SNAPPABLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_PRESS_LOCK):
  const
    LV_OBJ_FLAG_PRESS_LOCK* = cuint(8192)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_PRESS_LOCK" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_EVENT_BUBBLE):
  const
    LV_OBJ_FLAG_EVENT_BUBBLE* = cuint(16384)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_EVENT_BUBBLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_GESTURE_BUBBLE):
  const
    LV_OBJ_FLAG_GESTURE_BUBBLE* = cuint(32768)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_GESTURE_BUBBLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_ADV_HITTEST):
  const
    LV_OBJ_FLAG_ADV_HITTEST* = cuint(65536)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_ADV_HITTEST" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_IGNORE_LAYOUT):
  const
    LV_OBJ_FLAG_IGNORE_LAYOUT* = cuint(131072)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_IGNORE_LAYOUT" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_FLOATING):
  const
    LV_OBJ_FLAG_FLOATING* = cuint(262144)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_FLOATING" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_OVERFLOW_VISIBLE):
  const
    LV_OBJ_FLAG_OVERFLOW_VISIBLE* = cuint(524288)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_OVERFLOW_VISIBLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_LAYOUT_1):
  const
    LV_OBJ_FLAG_LAYOUT_1* = cuint(8388608)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_LAYOUT_1" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_LAYOUT_2):
  const
    LV_OBJ_FLAG_LAYOUT_2* = cuint(16777216)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_LAYOUT_2" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_WIDGET_1):
  const
    LV_OBJ_FLAG_WIDGET_1* = cuint(33554432)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_WIDGET_1" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_WIDGET_2):
  const
    LV_OBJ_FLAG_WIDGET_2* = cuint(67108864)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_WIDGET_2" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_USER_1):
  const
    LV_OBJ_FLAG_USER_1* = cuint(134217728)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_USER_1" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_USER_2):
  const
    LV_OBJ_FLAG_USER_2* = cuint(268435456)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_USER_2" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_USER_3):
  const
    LV_OBJ_FLAG_USER_3* = cuint(536870912)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_USER_3" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_USER_4):
  const
    LV_OBJ_FLAG_USER_4* = cuint(1073741824)
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_USER_4" &
        " already exists, not redeclaring")
when not declared(LV_SCROLLBAR_MODE_OFF):
  const
    LV_SCROLLBAR_MODE_OFF* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_SCROLLBAR_MODE_OFF" &
        " already exists, not redeclaring")
when not declared(LV_SCROLLBAR_MODE_ON):
  const
    LV_SCROLLBAR_MODE_ON* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_SCROLLBAR_MODE_ON" &
        " already exists, not redeclaring")
when not declared(LV_SCROLLBAR_MODE_ACTIVE):
  const
    LV_SCROLLBAR_MODE_ACTIVE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_SCROLLBAR_MODE_ACTIVE" &
        " already exists, not redeclaring")
when not declared(LV_SCROLLBAR_MODE_AUTO):
  const
    LV_SCROLLBAR_MODE_AUTO* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_SCROLLBAR_MODE_AUTO" &
        " already exists, not redeclaring")
when not declared(LV_SCROLL_SNAP_NONE):
  const
    LV_SCROLL_SNAP_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_SCROLL_SNAP_NONE" &
        " already exists, not redeclaring")
when not declared(LV_SCROLL_SNAP_START):
  const
    LV_SCROLL_SNAP_START* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_SCROLL_SNAP_START" &
        " already exists, not redeclaring")
when not declared(LV_SCROLL_SNAP_END):
  const
    LV_SCROLL_SNAP_END* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_SCROLL_SNAP_END" &
        " already exists, not redeclaring")
when not declared(LV_SCROLL_SNAP_CENTER):
  const
    LV_SCROLL_SNAP_CENTER* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_SCROLL_SNAP_CENTER" &
        " already exists, not redeclaring")
when not declared(LV_KEY_UP):
  const
    LV_KEY_UP* = cuint(17)
else:
  static :
    hint("Declaration of " & "LV_KEY_UP" & " already exists, not redeclaring")
when not declared(LV_KEY_DOWN):
  const
    LV_KEY_DOWN* = cuint(18)
else:
  static :
    hint("Declaration of " & "LV_KEY_DOWN" & " already exists, not redeclaring")
when not declared(LV_KEY_RIGHT):
  const
    LV_KEY_RIGHT* = cuint(19)
else:
  static :
    hint("Declaration of " & "LV_KEY_RIGHT" & " already exists, not redeclaring")
when not declared(LV_KEY_LEFT):
  const
    LV_KEY_LEFT* = cuint(20)
else:
  static :
    hint("Declaration of " & "LV_KEY_LEFT" & " already exists, not redeclaring")
when not declared(LV_KEY_ESC):
  const
    LV_KEY_ESC* = cuint(27)
else:
  static :
    hint("Declaration of " & "LV_KEY_ESC" & " already exists, not redeclaring")
when not declared(LV_KEY_DEL):
  const
    LV_KEY_DEL* = cuint(127)
else:
  static :
    hint("Declaration of " & "LV_KEY_DEL" & " already exists, not redeclaring")
when not declared(LV_KEY_BACKSPACE):
  const
    LV_KEY_BACKSPACE* = cuint(8)
else:
  static :
    hint("Declaration of " & "LV_KEY_BACKSPACE" &
        " already exists, not redeclaring")
when not declared(LV_KEY_ENTER):
  const
    LV_KEY_ENTER* = cuint(10)
else:
  static :
    hint("Declaration of " & "LV_KEY_ENTER" & " already exists, not redeclaring")
when not declared(LV_KEY_NEXT):
  const
    LV_KEY_NEXT* = cuint(9)
else:
  static :
    hint("Declaration of " & "LV_KEY_NEXT" & " already exists, not redeclaring")
when not declared(LV_KEY_PREV):
  const
    LV_KEY_PREV* = cuint(11)
else:
  static :
    hint("Declaration of " & "LV_KEY_PREV" & " already exists, not redeclaring")
when not declared(LV_KEY_HOME):
  const
    LV_KEY_HOME* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_KEY_HOME" & " already exists, not redeclaring")
when not declared(LV_KEY_END):
  const
    LV_KEY_END* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_KEY_END" & " already exists, not redeclaring")
when not declared(LV_FONT_FMT_TXT_CMAP_FORMAT0_FULL):
  const
    LV_FONT_FMT_TXT_CMAP_FORMAT0_FULL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_FONT_FMT_TXT_CMAP_FORMAT0_FULL" &
        " already exists, not redeclaring")
when not declared(LV_FONT_FMT_TXT_CMAP_SPARSE_FULL):
  const
    LV_FONT_FMT_TXT_CMAP_SPARSE_FULL* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_FONT_FMT_TXT_CMAP_SPARSE_FULL" &
        " already exists, not redeclaring")
when not declared(LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY):
  const
    LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY" &
        " already exists, not redeclaring")
when not declared(LV_FONT_FMT_TXT_CMAP_SPARSE_TINY):
  const
    LV_FONT_FMT_TXT_CMAP_SPARSE_TINY* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_FONT_FMT_TXT_CMAP_SPARSE_TINY" &
        " already exists, not redeclaring")
when not declared(LV_ARC_MODE_NORMAL):
  const
    LV_ARC_MODE_NORMAL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_ARC_MODE_NORMAL" &
        " already exists, not redeclaring")
when not declared(LV_ARC_MODE_SYMMETRICAL):
  const
    LV_ARC_MODE_SYMMETRICAL* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_ARC_MODE_SYMMETRICAL" &
        " already exists, not redeclaring")
when not declared(LV_ARC_MODE_REVERSE):
  const
    LV_ARC_MODE_REVERSE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_ARC_MODE_REVERSE" &
        " already exists, not redeclaring")
when not declared(LV_IMG_SIZE_MODE_VIRTUAL):
  const
    LV_IMG_SIZE_MODE_VIRTUAL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_IMG_SIZE_MODE_VIRTUAL" &
        " already exists, not redeclaring")
when not declared(LV_IMG_SIZE_MODE_REAL):
  const
    LV_IMG_SIZE_MODE_REAL* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_IMG_SIZE_MODE_REAL" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_LONG_WRAP):
  const
    LV_LABEL_LONG_WRAP* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_LABEL_LONG_WRAP" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_LONG_DOT):
  const
    LV_LABEL_LONG_DOT* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_LABEL_LONG_DOT" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_LONG_SCROLL):
  const
    LV_LABEL_LONG_SCROLL* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_LABEL_LONG_SCROLL" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_LONG_SCROLL_CIRCULAR):
  const
    LV_LABEL_LONG_SCROLL_CIRCULAR* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_LABEL_LONG_SCROLL_CIRCULAR" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_LONG_CLIP):
  const
    LV_LABEL_LONG_CLIP* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_LABEL_LONG_CLIP" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_CTRL_MERGE_RIGHT):
  const
    LV_TABLE_CELL_CTRL_MERGE_RIGHT* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_CTRL_MERGE_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_CTRL_TEXT_CROP):
  const
    LV_TABLE_CELL_CTRL_TEXT_CROP* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_CTRL_TEXT_CROP" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_CTRL_CUSTOM_1):
  const
    LV_TABLE_CELL_CTRL_CUSTOM_1* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_CTRL_CUSTOM_1" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_CTRL_CUSTOM_2):
  const
    LV_TABLE_CELL_CTRL_CUSTOM_2* = cuint(32)
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_CTRL_CUSTOM_2" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_CTRL_CUSTOM_3):
  const
    LV_TABLE_CELL_CTRL_CUSTOM_3* = cuint(64)
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_CTRL_CUSTOM_3" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_CTRL_CUSTOM_4):
  const
    LV_TABLE_CELL_CTRL_CUSTOM_4* = cuint(128)
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_CTRL_CUSTOM_4" &
        " already exists, not redeclaring")
when not declared(LV_BAR_MODE_NORMAL):
  const
    LV_BAR_MODE_NORMAL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_BAR_MODE_NORMAL" &
        " already exists, not redeclaring")
when not declared(LV_BAR_MODE_SYMMETRICAL):
  const
    LV_BAR_MODE_SYMMETRICAL* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_BAR_MODE_SYMMETRICAL" &
        " already exists, not redeclaring")
when not declared(LV_BAR_MODE_RANGE):
  const
    LV_BAR_MODE_RANGE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_BAR_MODE_RANGE" &
        " already exists, not redeclaring")
when not declared(LV_SLIDER_MODE_NORMAL):
  const
    LV_SLIDER_MODE_NORMAL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_SLIDER_MODE_NORMAL" &
        " already exists, not redeclaring")
when not declared(LV_SLIDER_MODE_SYMMETRICAL):
  const
    LV_SLIDER_MODE_SYMMETRICAL* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_SLIDER_MODE_SYMMETRICAL" &
        " already exists, not redeclaring")
when not declared(LV_SLIDER_MODE_RANGE):
  const
    LV_SLIDER_MODE_RANGE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_SLIDER_MODE_RANGE" &
        " already exists, not redeclaring")
when not declared(internal_LV_BTNMATRIX_WIDTH):
  const
    internal_LV_BTNMATRIX_WIDTH* = cuint(15)
else:
  static :
    hint("Declaration of " & "internal_LV_BTNMATRIX_WIDTH" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_HIDDEN):
  const
    LV_BTNMATRIX_CTRL_HIDDEN* = cuint(16)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_HIDDEN" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_NO_REPEAT):
  const
    LV_BTNMATRIX_CTRL_NO_REPEAT* = cuint(32)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_NO_REPEAT" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_DISABLED):
  const
    LV_BTNMATRIX_CTRL_DISABLED* = cuint(64)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_DISABLED" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_CHECKABLE):
  const
    LV_BTNMATRIX_CTRL_CHECKABLE* = cuint(128)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_CHECKABLE" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_CHECKED):
  const
    LV_BTNMATRIX_CTRL_CHECKED* = cuint(256)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_CHECKED" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_CLICK_TRIG):
  const
    LV_BTNMATRIX_CTRL_CLICK_TRIG* = cuint(512)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_CLICK_TRIG" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_POPOVER):
  const
    LV_BTNMATRIX_CTRL_POPOVER* = cuint(1024)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_POPOVER" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_RECOLOR):
  const
    LV_BTNMATRIX_CTRL_RECOLOR* = cuint(2048)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_RECOLOR" &
        " already exists, not redeclaring")
when not declared(internal_LV_BTNMATRIX_CTRL_RESERVED_1):
  const
    internal_LV_BTNMATRIX_CTRL_RESERVED_1* = cuint(4096)
else:
  static :
    hint("Declaration of " & "internal_LV_BTNMATRIX_CTRL_RESERVED_1" &
        " already exists, not redeclaring")
when not declared(internal_LV_BTNMATRIX_CTRL_RESERVED_2):
  const
    internal_LV_BTNMATRIX_CTRL_RESERVED_2* = cuint(8192)
else:
  static :
    hint("Declaration of " & "internal_LV_BTNMATRIX_CTRL_RESERVED_2" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_CUSTOM_1):
  const
    LV_BTNMATRIX_CTRL_CUSTOM_1* = cuint(16384)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_CUSTOM_1" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_CTRL_CUSTOM_2):
  const
    LV_BTNMATRIX_CTRL_CUSTOM_2* = cuint(32768)
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_CTRL_CUSTOM_2" &
        " already exists, not redeclaring")
when not declared(LV_ROLLER_MODE_NORMAL):
  const
    LV_ROLLER_MODE_NORMAL* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_ROLLER_MODE_NORMAL" &
        " already exists, not redeclaring")
when not declared(LV_ROLLER_MODE_INFINITE):
  const
    LV_ROLLER_MODE_INFINITE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_ROLLER_MODE_INFINITE" &
        " already exists, not redeclaring")
when not declared(LV_PART_TEXTAREA_PLACEHOLDER):
  const
    LV_PART_TEXTAREA_PLACEHOLDER* = cuint(524288)
else:
  static :
    hint("Declaration of " & "LV_PART_TEXTAREA_PLACEHOLDER" &
        " already exists, not redeclaring")
when not declared(LV_ANIM_IMG_PART_MAIN):
  const
    LV_ANIM_IMG_PART_MAIN* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_ANIM_IMG_PART_MAIN" &
        " already exists, not redeclaring")
when not declared(LV_CHART_TYPE_NONE):
  const
    LV_CHART_TYPE_NONE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_CHART_TYPE_NONE" &
        " already exists, not redeclaring")
when not declared(LV_CHART_TYPE_LINE):
  const
    LV_CHART_TYPE_LINE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_CHART_TYPE_LINE" &
        " already exists, not redeclaring")
when not declared(LV_CHART_TYPE_BAR):
  const
    LV_CHART_TYPE_BAR* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_CHART_TYPE_BAR" &
        " already exists, not redeclaring")
when not declared(LV_CHART_TYPE_SCATTER):
  const
    LV_CHART_TYPE_SCATTER* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_CHART_TYPE_SCATTER" &
        " already exists, not redeclaring")
when not declared(LV_CHART_UPDATE_MODE_SHIFT):
  const
    LV_CHART_UPDATE_MODE_SHIFT* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_CHART_UPDATE_MODE_SHIFT" &
        " already exists, not redeclaring")
when not declared(LV_CHART_UPDATE_MODE_CIRCULAR):
  const
    LV_CHART_UPDATE_MODE_CIRCULAR* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_CHART_UPDATE_MODE_CIRCULAR" &
        " already exists, not redeclaring")
when not declared(LV_CHART_AXIS_PRIMARY_Y):
  const
    LV_CHART_AXIS_PRIMARY_Y* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_CHART_AXIS_PRIMARY_Y" &
        " already exists, not redeclaring")
when not declared(LV_CHART_AXIS_SECONDARY_Y):
  const
    LV_CHART_AXIS_SECONDARY_Y* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_CHART_AXIS_SECONDARY_Y" &
        " already exists, not redeclaring")
when not declared(LV_CHART_AXIS_PRIMARY_X):
  const
    LV_CHART_AXIS_PRIMARY_X* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_CHART_AXIS_PRIMARY_X" &
        " already exists, not redeclaring")
when not declared(LV_CHART_AXIS_SECONDARY_X):
  const
    LV_CHART_AXIS_SECONDARY_X* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_CHART_AXIS_SECONDARY_X" &
        " already exists, not redeclaring")
when not declared(internal_LV_CHART_AXIS_LAST):
  const
    internal_LV_CHART_AXIS_LAST* = cuint(5)
else:
  static :
    hint("Declaration of " & "internal_LV_CHART_AXIS_LAST" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_TEXT_LOWER):
  const
    LV_KEYBOARD_MODE_TEXT_LOWER* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_TEXT_LOWER" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_TEXT_UPPER):
  const
    LV_KEYBOARD_MODE_TEXT_UPPER* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_TEXT_UPPER" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_SPECIAL):
  const
    LV_KEYBOARD_MODE_SPECIAL* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_SPECIAL" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_NUMBER):
  const
    LV_KEYBOARD_MODE_NUMBER* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_NUMBER" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_USER_1):
  const
    LV_KEYBOARD_MODE_USER_1* = cuint(4)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_USER_1" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_USER_2):
  const
    LV_KEYBOARD_MODE_USER_2* = cuint(5)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_USER_2" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_USER_3):
  const
    LV_KEYBOARD_MODE_USER_3* = cuint(6)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_USER_3" &
        " already exists, not redeclaring")
when not declared(LV_KEYBOARD_MODE_USER_4):
  const
    LV_KEYBOARD_MODE_USER_4* = cuint(7)
else:
  static :
    hint("Declaration of " & "LV_KEYBOARD_MODE_USER_4" &
        " already exists, not redeclaring")
when not declared(LV_MENU_HEADER_TOP_FIXED):
  const
    LV_MENU_HEADER_TOP_FIXED* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_MENU_HEADER_TOP_FIXED" &
        " already exists, not redeclaring")
when not declared(LV_MENU_HEADER_TOP_UNFIXED):
  const
    LV_MENU_HEADER_TOP_UNFIXED* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_MENU_HEADER_TOP_UNFIXED" &
        " already exists, not redeclaring")
when not declared(LV_MENU_HEADER_BOTTOM_FIXED):
  const
    LV_MENU_HEADER_BOTTOM_FIXED* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_MENU_HEADER_BOTTOM_FIXED" &
        " already exists, not redeclaring")
when not declared(LV_MENU_ROOT_BACK_BTN_DISABLED):
  const
    LV_MENU_ROOT_BACK_BTN_DISABLED* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_MENU_ROOT_BACK_BTN_DISABLED" &
        " already exists, not redeclaring")
when not declared(LV_MENU_ROOT_BACK_BTN_ENABLED):
  const
    LV_MENU_ROOT_BACK_BTN_ENABLED* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_MENU_ROOT_BACK_BTN_ENABLED" &
        " already exists, not redeclaring")
when not declared(LV_METER_INDICATOR_TYPE_NEEDLE_IMG):
  const
    LV_METER_INDICATOR_TYPE_NEEDLE_IMG* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_METER_INDICATOR_TYPE_NEEDLE_IMG" &
        " already exists, not redeclaring")
when not declared(LV_METER_INDICATOR_TYPE_NEEDLE_LINE):
  const
    LV_METER_INDICATOR_TYPE_NEEDLE_LINE* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_METER_INDICATOR_TYPE_NEEDLE_LINE" &
        " already exists, not redeclaring")
when not declared(LV_METER_INDICATOR_TYPE_SCALE_LINES):
  const
    LV_METER_INDICATOR_TYPE_SCALE_LINES* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_METER_INDICATOR_TYPE_SCALE_LINES" &
        " already exists, not redeclaring")
when not declared(LV_METER_INDICATOR_TYPE_ARC):
  const
    LV_METER_INDICATOR_TYPE_ARC* = cuint(3)
else:
  static :
    hint("Declaration of " & "LV_METER_INDICATOR_TYPE_ARC" &
        " already exists, not redeclaring")
when not declared(LV_COLORWHEEL_MODE_HUE):
  const
    LV_COLORWHEEL_MODE_HUE* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_COLORWHEEL_MODE_HUE" &
        " already exists, not redeclaring")
when not declared(LV_COLORWHEEL_MODE_SATURATION):
  const
    LV_COLORWHEEL_MODE_SATURATION* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_COLORWHEEL_MODE_SATURATION" &
        " already exists, not redeclaring")
when not declared(LV_COLORWHEEL_MODE_VALUE):
  const
    LV_COLORWHEEL_MODE_VALUE* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_COLORWHEEL_MODE_VALUE" &
        " already exists, not redeclaring")
when not declared(LV_SPAN_OVERFLOW_CLIP):
  const
    LV_SPAN_OVERFLOW_CLIP* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_SPAN_OVERFLOW_CLIP" &
        " already exists, not redeclaring")
when not declared(LV_SPAN_OVERFLOW_ELLIPSIS):
  const
    LV_SPAN_OVERFLOW_ELLIPSIS* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_SPAN_OVERFLOW_ELLIPSIS" &
        " already exists, not redeclaring")
when not declared(LV_SPAN_MODE_FIXED):
  const
    LV_SPAN_MODE_FIXED* = cuint(0)
else:
  static :
    hint("Declaration of " & "LV_SPAN_MODE_FIXED" &
        " already exists, not redeclaring")
when not declared(LV_SPAN_MODE_EXPAND):
  const
    LV_SPAN_MODE_EXPAND* = cuint(1)
else:
  static :
    hint("Declaration of " & "LV_SPAN_MODE_EXPAND" &
        " already exists, not redeclaring")
when not declared(LV_SPAN_MODE_BREAK):
  const
    LV_SPAN_MODE_BREAK* = cuint(2)
else:
  static :
    hint("Declaration of " & "LV_SPAN_MODE_BREAK" &
        " already exists, not redeclaring")
type
  enum_lv_anim_enable_t_570426436* {.size: sizeof(cuint).} = enum
    LV_ANIM_OFF = 0, LV_ANIM_ON = 1
type
  enum_lv_palette_t_570426528* {.size: sizeof(cuint).} = enum
    LV_PALETTE_RED = 0, LV_PALETTE_PINK = 1, LV_PALETTE_PURPLE = 2,
    LV_PALETTE_DEEP_PURPLE = 3, LV_PALETTE_INDIGO = 4, LV_PALETTE_BLUE = 5,
    LV_PALETTE_LIGHT_BLUE = 6, LV_PALETTE_CYAN = 7, LV_PALETTE_TEAL = 8,
    LV_PALETTE_GREEN = 9, LV_PALETTE_LIGHT_GREEN = 10, LV_PALETTE_LIME = 11,
    LV_PALETTE_YELLOW = 12, LV_PALETTE_AMBER = 13, LV_PALETTE_ORANGE = 14,
    LV_PALETTE_DEEP_ORANGE = 15, LV_PALETTE_BROWN = 16,
    LV_PALETTE_BLUE_GREY = 17, LV_PALETTE_GREY = 18,
    internal_LV_PALETTE_LAST = 19, LV_PALETTE_NONE = 255
type
  enum_lv_style_prop_t_570426562* {.size: sizeof(cuint).} = enum
    LV_STYLE_PROP_INV = 0, LV_STYLE_WIDTH = 1, LV_STYLE_MIN_WIDTH = 2,
    LV_STYLE_MAX_WIDTH = 3, LV_STYLE_HEIGHT = 4, LV_STYLE_MIN_HEIGHT = 5,
    LV_STYLE_MAX_HEIGHT = 6, LV_STYLE_X = 7, LV_STYLE_Y = 8, LV_STYLE_ALIGN = 9,
    LV_STYLE_LAYOUT = 10, LV_STYLE_RADIUS = 11, LV_STYLE_PAD_TOP = 16,
    LV_STYLE_PAD_BOTTOM = 17, LV_STYLE_PAD_LEFT = 18, LV_STYLE_PAD_RIGHT = 19,
    LV_STYLE_PAD_ROW = 20, LV_STYLE_PAD_COLUMN = 21, LV_STYLE_BASE_DIR = 22,
    LV_STYLE_CLIP_CORNER = 23, LV_STYLE_BG_COLOR = 32, LV_STYLE_BG_OPA = 33,
    LV_STYLE_BG_GRAD_COLOR = 34, LV_STYLE_BG_GRAD_DIR = 35,
    LV_STYLE_BG_MAIN_STOP = 36, LV_STYLE_BG_GRAD_STOP = 37,
    LV_STYLE_BG_GRAD = 38, LV_STYLE_BG_DITHER_MODE = 39,
    LV_STYLE_BG_IMG_SRC = 40, LV_STYLE_BG_IMG_OPA = 41,
    LV_STYLE_BG_IMG_RECOLOR = 42, LV_STYLE_BG_IMG_RECOLOR_OPA = 43,
    LV_STYLE_BG_IMG_TILED = 44, LV_STYLE_BORDER_COLOR = 48,
    LV_STYLE_BORDER_OPA = 49, LV_STYLE_BORDER_WIDTH = 50,
    LV_STYLE_BORDER_SIDE = 51, LV_STYLE_BORDER_POST = 52,
    LV_STYLE_OUTLINE_WIDTH = 53, LV_STYLE_OUTLINE_COLOR = 54,
    LV_STYLE_OUTLINE_OPA = 55, LV_STYLE_OUTLINE_PAD = 56,
    LV_STYLE_SHADOW_WIDTH = 64, LV_STYLE_SHADOW_OFS_X = 65,
    LV_STYLE_SHADOW_OFS_Y = 66, LV_STYLE_SHADOW_SPREAD = 67,
    LV_STYLE_SHADOW_COLOR = 68, LV_STYLE_SHADOW_OPA = 69, LV_STYLE_IMG_OPA = 70,
    LV_STYLE_IMG_RECOLOR = 71, LV_STYLE_IMG_RECOLOR_OPA = 72,
    LV_STYLE_LINE_WIDTH = 73, LV_STYLE_LINE_DASH_WIDTH = 74,
    LV_STYLE_LINE_DASH_GAP = 75, LV_STYLE_LINE_ROUNDED = 76,
    LV_STYLE_LINE_COLOR = 77, LV_STYLE_LINE_OPA = 78, LV_STYLE_ARC_WIDTH = 80,
    LV_STYLE_ARC_ROUNDED = 81, LV_STYLE_ARC_COLOR = 82, LV_STYLE_ARC_OPA = 83,
    LV_STYLE_ARC_IMG_SRC = 84, LV_STYLE_TEXT_COLOR = 85, LV_STYLE_TEXT_OPA = 86,
    LV_STYLE_TEXT_FONT = 87, LV_STYLE_TEXT_LETTER_SPACE = 88,
    LV_STYLE_TEXT_LINE_SPACE = 89, LV_STYLE_TEXT_DECOR = 90,
    LV_STYLE_TEXT_ALIGN = 91, LV_STYLE_OPA = 96, LV_STYLE_OPA_LAYERED = 97,
    LV_STYLE_COLOR_FILTER_DSC = 98, LV_STYLE_COLOR_FILTER_OPA = 99,
    LV_STYLE_ANIM = 100, LV_STYLE_ANIM_TIME = 101, LV_STYLE_ANIM_SPEED = 102,
    LV_STYLE_TRANSITION = 103, LV_STYLE_BLEND_MODE = 104,
    LV_STYLE_TRANSFORM_WIDTH = 105, LV_STYLE_TRANSFORM_HEIGHT = 106,
    LV_STYLE_TRANSLATE_X = 107, LV_STYLE_TRANSLATE_Y = 108,
    LV_STYLE_TRANSFORM_ZOOM = 109, LV_STYLE_TRANSFORM_ANGLE = 110,
    LV_STYLE_TRANSFORM_PIVOT_X = 111, LV_STYLE_TRANSFORM_PIVOT_Y = 112,
    internal_LV_STYLE_NUM_BUILT_IN_PROPS = 113, LV_STYLE_PROP_ANY = 65535
when not declared(internal_LV_STYLE_LAST_BUILT_IN_PROP):
  const
    internal_LV_STYLE_LAST_BUILT_IN_PROP* = enum_lv_style_prop_t_570426562.LV_STYLE_TRANSFORM_PIVOT_Y
else:
  static :
    hint("Declaration of " & "internal_LV_STYLE_LAST_BUILT_IN_PROP" &
        " already exists, not redeclaring")
when not declared(internal_LV_STYLE_PROP_CONST):
  const
    internal_LV_STYLE_PROP_CONST* = enum_lv_style_prop_t_570426562.LV_STYLE_PROP_ANY
else:
  static :
    hint("Declaration of " & "internal_LV_STYLE_PROP_CONST" &
        " already exists, not redeclaring")
type
  enum_lv_fs_whence_t_570426594* {.size: sizeof(cuint).} = enum
    LV_FS_SEEK_SET = 0, LV_FS_SEEK_CUR = 1, LV_FS_SEEK_END = 2
type
  enum_lv_draw_layer_flags_t_570426724* {.size: sizeof(cuint).} = enum
    LV_DRAW_LAYER_FLAG_NONE = 0, LV_DRAW_LAYER_FLAG_HAS_ALPHA = 1,
    LV_DRAW_LAYER_FLAG_CAN_SUBDIVIDE = 2
type
  enum_lv_disp_rot_t_570426748* {.size: sizeof(cuint).} = enum
    LV_DISP_ROT_NONE = 0, LV_DISP_ROT_90 = 1, LV_DISP_ROT_180 = 2,
    LV_DISP_ROT_270 = 3
type
  enum_lv_indev_type_t_570426762* {.size: sizeof(cuint).} = enum
    LV_INDEV_TYPE_NONE = 0, LV_INDEV_TYPE_POINTER = 1, LV_INDEV_TYPE_KEYPAD = 2,
    LV_INDEV_TYPE_BUTTON = 3, LV_INDEV_TYPE_ENCODER = 4
type
  enum_lv_indev_state_t_570426766* {.size: sizeof(cuint).} = enum
    LV_INDEV_STATE_RELEASED = 0, LV_INDEV_STATE_PRESSED = 1
type
  enum_lv_obj_draw_part_type_t_570426794* {.size: sizeof(cuint).} = enum
    LV_OBJ_DRAW_PART_RECTANGLE = 0, LV_OBJ_DRAW_PART_BORDER_POST = 1,
    LV_OBJ_DRAW_PART_SCROLLBAR = 2
type
  enum_lv_obj_tree_walk_res_t_570426798* {.size: sizeof(cuint).} = enum
    LV_OBJ_TREE_WALK_NEXT = 0, LV_OBJ_TREE_WALK_SKIP_CHILDREN = 1,
    LV_OBJ_TREE_WALK_END = 2
type
  enum_lv_style_state_cmp_t_570426808* {.size: sizeof(cuint).} = enum
    internal_LV_STYLE_STATE_CMP_SAME = 0,
    internal_LV_STYLE_STATE_CMP_DIFF_REDRAW = 1,
    internal_LV_STYLE_STATE_CMP_DIFF_DRAW_PAD = 2,
    internal_LV_STYLE_STATE_CMP_DIFF_LAYOUT = 3
type
  enum_lv_cover_res_t_570426822* {.size: sizeof(cuint).} = enum
    LV_COVER_RES_COVER = 0, LV_COVER_RES_NOT_COVER = 1, LV_COVER_RES_MASKED = 2
type
  enum_lv_layer_type_t_570426826* {.size: sizeof(cuint).} = enum
    LV_LAYER_TYPE_NONE = 0, LV_LAYER_TYPE_SIMPLE = 1,
    LV_LAYER_TYPE_TRANSFORM = 2
type
  enum_lv_obj_class_editable_t_570426836* {.size: sizeof(cuint).} = enum
    LV_OBJ_CLASS_EDITABLE_INHERIT = 0, LV_OBJ_CLASS_EDITABLE_TRUE = 1,
    LV_OBJ_CLASS_EDITABLE_FALSE = 2
type
  enum_lv_obj_class_group_def_t_570426840* {.size: sizeof(cuint).} = enum
    LV_OBJ_CLASS_GROUP_DEF_INHERIT = 0, LV_OBJ_CLASS_GROUP_DEF_TRUE = 1,
    LV_OBJ_CLASS_GROUP_DEF_FALSE = 2
type
  enum_lv_event_code_t_570426850* {.size: sizeof(cuint).} = enum
    LV_EVENT_ALL = 0, LV_EVENT_PRESSED = 1, LV_EVENT_PRESSING = 2,
    LV_EVENT_PRESS_LOST = 3, LV_EVENT_SHORT_CLICKED = 4,
    LV_EVENT_LONG_PRESSED = 5, LV_EVENT_LONG_PRESSED_REPEAT = 6,
    LV_EVENT_CLICKED = 7, LV_EVENT_RELEASED = 8, LV_EVENT_SCROLL_BEGIN = 9,
    LV_EVENT_SCROLL_END = 10, LV_EVENT_SCROLL = 11, LV_EVENT_GESTURE = 12,
    LV_EVENT_KEY = 13, LV_EVENT_FOCUSED = 14, LV_EVENT_DEFOCUSED = 15,
    LV_EVENT_LEAVE = 16, LV_EVENT_HIT_TEST = 17, LV_EVENT_COVER_CHECK = 18,
    LV_EVENT_REFR_EXT_DRAW_SIZE = 19, LV_EVENT_DRAW_MAIN_BEGIN = 20,
    LV_EVENT_DRAW_MAIN = 21, LV_EVENT_DRAW_MAIN_END = 22,
    LV_EVENT_DRAW_POST_BEGIN = 23, LV_EVENT_DRAW_POST = 24,
    LV_EVENT_DRAW_POST_END = 25, LV_EVENT_DRAW_PART_BEGIN = 26,
    LV_EVENT_DRAW_PART_END = 27, LV_EVENT_VALUE_CHANGED = 28,
    LV_EVENT_INSERT = 29, LV_EVENT_REFRESH = 30, LV_EVENT_READY = 31,
    LV_EVENT_CANCEL = 32, LV_EVENT_DELETE = 33, LV_EVENT_CHILD_CHANGED = 34,
    LV_EVENT_CHILD_CREATED = 35, LV_EVENT_CHILD_DELETED = 36,
    LV_EVENT_SCREEN_UNLOAD_START = 37, LV_EVENT_SCREEN_LOAD_START = 38,
    LV_EVENT_SCREEN_LOADED = 39, LV_EVENT_SCREEN_UNLOADED = 40,
    LV_EVENT_SIZE_CHANGED = 41, LV_EVENT_STYLE_CHANGED = 42,
    LV_EVENT_LAYOUT_CHANGED = 43, LV_EVENT_GET_SELF_SIZE = 44,
    internal_LV_EVENT_LAST = 45, LV_EVENT_PREPROCESS = 128
type
  enum_lv_group_refocus_policy_t_570426874* {.size: sizeof(cuint).} = enum
    LV_GROUP_REFOCUS_POLICY_NEXT = 0, LV_GROUP_REFOCUS_POLICY_PREV = 1
type
  enum_lv_scr_load_anim_t_570426888* {.size: sizeof(cuint).} = enum
    LV_SCR_LOAD_ANIM_NONE = 0, LV_SCR_LOAD_ANIM_OVER_LEFT = 1,
    LV_SCR_LOAD_ANIM_OVER_RIGHT = 2, LV_SCR_LOAD_ANIM_OVER_TOP = 3,
    LV_SCR_LOAD_ANIM_OVER_BOTTOM = 4, LV_SCR_LOAD_ANIM_MOVE_LEFT = 5,
    LV_SCR_LOAD_ANIM_MOVE_RIGHT = 6, LV_SCR_LOAD_ANIM_MOVE_TOP = 7,
    LV_SCR_LOAD_ANIM_MOVE_BOTTOM = 8, LV_SCR_LOAD_ANIM_FADE_IN = 9,
    LV_SCR_LOAD_ANIM_FADE_OUT = 10, LV_SCR_LOAD_ANIM_OUT_LEFT = 11,
    LV_SCR_LOAD_ANIM_OUT_RIGHT = 12, LV_SCR_LOAD_ANIM_OUT_TOP = 13,
    LV_SCR_LOAD_ANIM_OUT_BOTTOM = 14
when not declared(LV_SCR_LOAD_ANIM_FADE_ON):
  const
    LV_SCR_LOAD_ANIM_FADE_ON* = enum_lv_scr_load_anim_t_570426888.LV_SCR_LOAD_ANIM_FADE_IN
else:
  static :
    hint("Declaration of " & "LV_SCR_LOAD_ANIM_FADE_ON" &
        " already exists, not redeclaring")
type
  enum_lv_font_fmt_txt_bitmap_format_t_570426910* {.size: sizeof(cuint).} = enum
    LV_FONT_FMT_TXT_PLAIN = 0, LV_FONT_FMT_TXT_COMPRESSED = 1
when not declared(LV_FONT_FMT_TXT_COMPRESSED_NO_PREFILTER):
  const
    LV_FONT_FMT_TXT_COMPRESSED_NO_PREFILTER* = enum_lv_font_fmt_txt_bitmap_format_t_570426910.LV_FONT_FMT_TXT_COMPRESSED
else:
  static :
    hint("Declaration of " & "LV_FONT_FMT_TXT_COMPRESSED_NO_PREFILTER" &
        " already exists, not redeclaring")
type
  enum_lv_arc_draw_part_type_t_570426928* {.size: sizeof(cuint).} = enum
    LV_ARC_DRAW_PART_BACKGROUND = 0, LV_ARC_DRAW_PART_FOREGROUND = 1,
    LV_ARC_DRAW_PART_KNOB = 2
type
  enum_lv_table_draw_part_type_t_570426962* {.size: sizeof(cuint).} = enum
    LV_TABLE_DRAW_PART_CELL = 0
type
  enum_lv_checkbox_draw_part_type_t_570426970* {.size: sizeof(cuint).} = enum
    LV_CHECKBOX_DRAW_PART_BOX = 0
type
  enum_lv_bar_draw_part_type_t_570426984* {.size: sizeof(cuint).} = enum
    LV_BAR_DRAW_PART_INDICATOR = 0
type
  enum_lv_slider_draw_part_type_t_570426994* {.size: sizeof(cuint).} = enum
    LV_SLIDER_DRAW_PART_KNOB = 0, LV_SLIDER_DRAW_PART_KNOB_LEFT = 1
type
  enum_lv_btnmatrix_draw_part_type_t_570427006* {.size: sizeof(cuint).} = enum
    LV_BTNMATRIX_DRAW_PART_BTN = 0
type
  enum_lv_flex_align_t_570427036* {.size: sizeof(cuint).} = enum
    LV_FLEX_ALIGN_START = 0, LV_FLEX_ALIGN_END = 1, LV_FLEX_ALIGN_CENTER = 2,
    LV_FLEX_ALIGN_SPACE_EVENLY = 3, LV_FLEX_ALIGN_SPACE_AROUND = 4,
    LV_FLEX_ALIGN_SPACE_BETWEEN = 5
type
  enum_lv_flex_flow_t_570427040* {.size: sizeof(cuint).} = enum
    LV_FLEX_FLOW_ROW = 0, LV_FLEX_FLOW_COLUMN = 1, LV_FLEX_FLOW_ROW_WRAP = 4,
    LV_FLEX_FLOW_COLUMN_WRAP = 5, LV_FLEX_FLOW_ROW_REVERSE = 8,
    LV_FLEX_FLOW_COLUMN_REVERSE = 9, LV_FLEX_FLOW_ROW_WRAP_REVERSE = 12,
    LV_FLEX_FLOW_COLUMN_WRAP_REVERSE = 13
type
  enum_lv_grid_align_t_570427044* {.size: sizeof(cuint).} = enum
    LV_GRID_ALIGN_START = 0, LV_GRID_ALIGN_CENTER = 1, LV_GRID_ALIGN_END = 2,
    LV_GRID_ALIGN_STRETCH = 3, LV_GRID_ALIGN_SPACE_EVENLY = 4,
    LV_GRID_ALIGN_SPACE_AROUND = 5, LV_GRID_ALIGN_SPACE_BETWEEN = 6
type
  enum_lv_chart_draw_part_type_t_570427086* {.size: sizeof(cuint).} = enum
    LV_CHART_DRAW_PART_DIV_LINE_INIT = 0, LV_CHART_DRAW_PART_DIV_LINE_HOR = 1,
    LV_CHART_DRAW_PART_DIV_LINE_VER = 2, LV_CHART_DRAW_PART_LINE_AND_POINT = 3,
    LV_CHART_DRAW_PART_BAR = 4, LV_CHART_DRAW_PART_CURSOR = 5,
    LV_CHART_DRAW_PART_TICK_LABEL = 6
type
  enum_lv_meter_draw_part_type_t_570427134* {.size: sizeof(cuint).} = enum
    LV_METER_DRAW_PART_ARC = 0, LV_METER_DRAW_PART_NEEDLE_LINE = 1,
    LV_METER_DRAW_PART_NEEDLE_IMG = 2, LV_METER_DRAW_PART_TICK = 3
type
  enum_lv_led_draw_part_type_t_570427168* {.size: sizeof(cuint).} = enum
    LV_LED_DRAW_PART_RECTANGLE = 0
type
  enum_lv_imgbtn_state_t_570427172* {.size: sizeof(cuint).} = enum
    LV_IMGBTN_STATE_RELEASED = 0, LV_IMGBTN_STATE_PRESSED = 1,
    LV_IMGBTN_STATE_DISABLED = 2, LV_IMGBTN_STATE_CHECKED_RELEASED = 3,
    LV_IMGBTN_STATE_CHECKED_PRESSED = 4, LV_IMGBTN_STATE_CHECKED_DISABLED = 5,
    internal_LV_IMGBTN_STATE_NUM = 6
when not declared(LV_TASK_PRIO_MID):
  type
    LV_TASK_PRIO_MID* = object
else:
  static :
    hint("Declaration of " & "LV_TASK_PRIO_MID" &
        " already exists, not redeclaring")
when not declared(struct_lv_anim_timeline_t):
  type
    struct_lv_anim_timeline_t* = object
else:
  static :
    hint("Declaration of " & "struct_lv_anim_timeline_t" &
        " already exists, not redeclaring")
when not declared(LV_COORD_MAX):
  type
    LV_COORD_MAX* = object
else:
  static :
    hint("Declaration of " & "LV_COORD_MAX" & " already exists, not redeclaring")
when not declared(compiler_builtin_va_list):
  type
    compiler_builtin_va_list* = object
else:
  static :
    hint("Declaration of " & "compiler_builtin_va_list" &
        " already exists, not redeclaring")
when not declared(struct_lv_event_dsc_t):
  type
    struct_lv_event_dsc_t* = object
else:
  static :
    hint("Declaration of " & "struct_lv_event_dsc_t" &
        " already exists, not redeclaring")
type
  lv_color_t_570426401 = lv_color16_t_570426509 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:235:50
  lv_res_t_570426406 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_types.h:47:17
  lv_uintptr_t_570426408 = uintptr_t_570426411 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_types.h:51:19
  uintptr_t_570426410 = culong ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/sys/_types/_uintptr_t.h:34:33
  lv_log_level_t_570426412 = int8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:42:16
  lv_timer_cb_t_570426414 = proc (a0: ptr struct_lv_timer_t_570426417): void {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_timer.h:39:16
  struct_lv_timer_t_570426416 {.pure, inheritable, bycopy.} = object
    period*: uint32          ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_timer.h:44:16
    last_run*: uint32
    timer_cb*: lv_timer_cb_t_570426415
    user_data*: pointer
    repeat_count*: int32
    paused* {.bitsize: 1'i64.}: uint32
  lv_timer_t_570426418 = struct_lv_timer_t_570426417 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_timer.h:51:3
  struct_lv_sqrt_res_t_570426420 {.pure, inheritable, bycopy.} = object
    i*: uint16               ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:32:9
    f*: uint16
  lv_sqrt_res_t_570426422 = struct_lv_sqrt_res_t_570426421 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:35:3
  struct_lv_mem_monitor_t_570426424 {.pure, inheritable, bycopy.} = object
    total_size*: uint32      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_mem.h:35:9
    free_cnt*: uint32
    free_size*: uint32
    free_biggest_size*: uint32
    used_cnt*: uint32
    max_used*: uint32
    used_pct*: uint8
    frag_pct*: uint8
  lv_mem_monitor_t_570426426 = struct_lv_mem_monitor_t_570426425 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_mem.h:44:3
  struct_lv_mem_buf_t_570426428 {.pure, inheritable, bycopy.} = object
    p*: pointer              ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_mem.h:46:9
    size*: uint16
    used* {.bitsize: 1'i64.}: uint8
  lv_mem_buf_t_570426430 = struct_lv_mem_buf_t_570426429 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_mem.h:50:3
  lv_mem_buf_arr_t_570426432 = array[16'i64, lv_mem_buf_t_570426431] ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_mem.h:52:22
  lv_async_cb_t_570426434 = proc (a0: pointer): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_async.h:30:16
  lv_anim_enable_t_570426438 = enum_lv_anim_enable_t_570426437 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:40:3
  lv_anim_path_cb_t_570426440 = proc (a0: ptr struct_lv_anim_t_570426443): int32 {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:46:19
  struct_lv_anim_t_570426442 {.pure, inheritable, bycopy.} = object
    var_field*: pointer      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:73:16
    exec_cb*: lv_anim_exec_xcb_t_570426445
    start_cb*: lv_anim_start_cb_t_570426451
    ready_cb*: lv_anim_ready_cb_t_570426449
    deleted_cb*: lv_anim_deleted_cb_t_570426455
    get_value_cb*: lv_anim_get_value_cb_t_570426453
    user_data*: pointer
    path_cb*: lv_anim_path_cb_t_570426441
    start_value*: int32
    current_value*: int32
    end_value*: int32
    time*: int32
    act_time*: int32
    playback_delay*: uint32
    playback_time*: uint32
    repeat_delay*: uint32
    repeat_cnt*: uint16
    early_apply* {.bitsize: 1'i64.}: uint8
    playback_now* {.bitsize: 1'i64.}: uint8
    run_round* {.bitsize: 1'i64.}: uint8
    start_cb_called* {.bitsize: 1'i64.}: uint8
  lv_anim_exec_xcb_t_570426444 = proc (a0: pointer; a1: int32): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:54:16
  lv_anim_custom_exec_cb_t_570426446 = proc (a0: ptr struct_lv_anim_t_570426443;
      a1: int32): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:58:16
  lv_anim_ready_cb_t_570426448 = proc (a0: ptr struct_lv_anim_t_570426443): void {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:61:16
  lv_anim_start_cb_t_570426450 = proc (a0: ptr struct_lv_anim_t_570426443): void {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:64:16
  lv_anim_get_value_cb_t_570426452 = proc (a0: ptr struct_lv_anim_t_570426443): int32 {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:67:19
  lv_anim_deleted_cb_t_570426454 = proc (a0: ptr struct_lv_anim_t_570426443): void {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:70:16
  lv_anim_t_570426456 = struct_lv_anim_t_570426443 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:99:3
  lv_anim_timeline_t_570426458 = struct_lv_anim_timeline_t ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim_timeline.h:28:36
  struct_lv_vaformat_t_570426460 {.pure, inheritable, bycopy.} = object
    fmt*: cstring            ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_printf.h:72:9
    va*: ptr va_list_570426463
  va_list_570426462 = compiler_builtin_va_list ## Generated based on /Library/Developer/CommandLineTools/usr/lib/clang/17/include/__stdarg_va_list.h:12:27
  lv_vaformat_t_570426464 = struct_lv_vaformat_t_570426461 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_printf.h:75:3
  lv_coord_t_570426466 = int16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:27:17
  struct_lv_point_t_570426468 {.pure, inheritable, bycopy.} = object
    x*: lv_coord_t_570426467 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:37:9
    y*: lv_coord_t_570426467
  lv_point_t_570426470 = struct_lv_point_t_570426469 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:40:3
  struct_lv_area_t_570426472 {.pure, inheritable, bycopy.} = object
    x1*: lv_coord_t_570426467 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:43:9
    y1*: lv_coord_t_570426467
    x2*: lv_coord_t_570426467
    y2*: lv_coord_t_570426467
  lv_area_t_570426474 = struct_lv_area_t_570426473 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:48:3
  lv_align_t_570426476 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:76:17
  lv_dir_t_570426478 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:89:17
  struct_lv_font_glyph_dsc_t_570426488 {.pure, inheritable, bycopy.} = object
    resolved_font*: ptr struct_lv_font_t_570426491 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:41:9
    adv_w*: uint16
    box_w*: uint16
    box_h*: uint16
    ofs_x*: int16
    ofs_y*: int16
    bpp* {.bitsize: 4'i64.}: uint8
    is_placeholder* {.bitsize: 1'i64.}: uint8
  struct_lv_font_t_570426490 {.pure, inheritable, bycopy.} = object
    get_glyph_dsc*: proc (a0: ptr struct_lv_font_t_570426491;
                          a1: ptr lv_font_glyph_dsc_t_570426493; a2: uint32;
                          a3: uint32): bool {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:64:16
    get_glyph_bitmap*: proc (a0: ptr struct_lv_font_t_570426491; a1: uint32): ptr uint8 {.
        cdecl.}
    line_height*: lv_coord_t_570426467
    base_line*: lv_coord_t_570426467
    subpx* {.bitsize: 2'i64.}: uint8
    underline_position*: int8
    underline_thickness*: int8
    dsc*: pointer
    fallback*: ptr struct_lv_font_t_570426491
    user_data*: pointer
  lv_font_glyph_dsc_t_570426492 = struct_lv_font_glyph_dsc_t_570426489 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:51:3
  lv_font_subpx_t_570426494 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:61:17
  lv_font_t_570426496 = struct_lv_font_t_570426491 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:84:3
  union_lv_color1_t_ch_t {.union, bycopy.} = object
    blue* {.bitsize: 1'i64.}: uint8
    green* {.bitsize: 1'i64.}: uint8
    red* {.bitsize: 1'i64.}: uint8
  union_lv_color1_t_570426498 {.union, bycopy.} = object
    full*: uint8             ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:190:9
    ch*: union_lv_color1_t_ch_t
  lv_color1_t_570426500 = union_lv_color1_t_570426499 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:197:3
  union_lv_color8_t_ch_t {.pure, inheritable, bycopy.} = object
    blue* {.bitsize: 2'i64.}: uint8
    green* {.bitsize: 3'i64.}: uint8
    red* {.bitsize: 3'i64.}: uint8
  union_lv_color8_t_570426502 {.union, bycopy.} = object
    ch*: union_lv_color8_t_ch_t ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:199:9
    full*: uint8
  lv_color8_t_570426504 = union_lv_color8_t_570426503 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:206:3
  union_lv_color16_t_ch_t {.pure, inheritable, bycopy.} = object
    green_h* {.bitsize: 3'i64.}: uint16
    red* {.bitsize: 5'i64.}: uint16
    blue* {.bitsize: 5'i64.}: uint16
    green_l* {.bitsize: 3'i64.}: uint16
  union_lv_color16_t_570426506 {.union, bycopy.} = object
    ch*: union_lv_color16_t_ch_t ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:208:9
    full*: uint16
  lv_color16_t_570426508 = union_lv_color16_t_570426507 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:222:3
  union_lv_color32_t_ch_t {.pure, inheritable, bycopy.} = object
    blue*: uint8
    green*: uint8
    red*: uint8
    alpha*: uint8
  union_lv_color32_t_570426510 {.union, bycopy.} = object
    ch*: union_lv_color32_t_ch_t ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:224:9
    full*: uint32
  lv_color32_t_570426512 = union_lv_color32_t_570426511 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:232:3
  lv_color_int_t_570426514 = uint16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:234:45
  struct_lv_color_hsv_t_570426516 {.pure, inheritable, bycopy.} = object
    h*: uint16               ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:237:9
    s*: uint8
    v*: uint8
  lv_color_hsv_t_570426518 = struct_lv_color_hsv_t_570426517 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:241:3
  lv_opa_t_570426520 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:245:17
  lv_color_filter_cb_t_570426522 = proc (a0: ptr struct_lv_color_filter_dsc_t_570426525;
      a1: lv_color_t_570426405; a2: lv_opa_t_570426521): lv_color_t_570426405 {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:250:22
  struct_lv_color_filter_dsc_t_570426524 {.pure, inheritable, bycopy.} = object
    filter_cb*: lv_color_filter_cb_t_570426523 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:252:16
    user_data*: pointer
  lv_color_filter_dsc_t_570426526 = struct_lv_color_filter_dsc_t_570426525 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:255:3
  lv_palette_t_570426530 = enum_lv_palette_t_570426529 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:280:3
  lv_text_flag_t_570426532 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:48:17
  lv_text_cmd_state_t_570426534 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:57:17
  lv_text_align_t_570426536 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:66:17
  lv_base_dir_t_570426538 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_bidi.h:42:17
  lv_blend_mode_t_570426540 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:94:17
  lv_text_decor_t_570426542 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:106:17
  lv_border_side_t_570426544 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:121:17
  lv_grad_dir_t_570426546 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:132:17
  lv_dither_mode_t_570426548 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:144:17
  struct_lv_gradient_stop_t_570426550 {.pure, inheritable, bycopy.} = object
    color*: lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:149:9
    frac*: uint8
  lv_gradient_stop_t_570426552 = struct_lv_gradient_stop_t_570426551 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:152:3
  struct_lv_grad_dsc_t_570426554 {.pure, inheritable, bycopy.} = object
    stops*: array[2'i64, lv_gradient_stop_t_570426553] ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:155:9
    stops_count*: uint8
    dir* {.bitsize: 3'i64.}: lv_grad_dir_t_570426547
    dither* {.bitsize: 3'i64.}: lv_dither_mode_t_570426549
  lv_grad_dsc_t_570426556 = struct_lv_grad_dsc_t_570426555 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:162:3
  union_lv_style_value_t_570426558 {.union, bycopy.} = object
    num*: int32              ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:167:9
    ptr_field*: pointer
    color*: lv_color_t_570426405
  lv_style_value_t_570426560 = union_lv_style_value_t_570426559 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:171:3
  lv_style_prop_t_570426564 = enum_lv_style_prop_t_570426563 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:285:3
  lv_style_res_t_570426566 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:293:17
  struct_lv_style_transition_dsc_t_570426568 {.pure, inheritable, bycopy.} = object
    props*: ptr lv_style_prop_t_570426565 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:298:9
    user_data*: pointer
    path_xcb*: lv_anim_path_cb_t_570426441
    time*: uint32
    delay*: uint32
  lv_style_transition_dsc_t_570426570 = struct_lv_style_transition_dsc_t_570426569 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:306:3
  struct_lv_style_const_prop_t_570426572 {.pure, inheritable, bycopy.} = object
    prop*: lv_style_prop_t_570426565 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:311:9
    value*: lv_style_value_t_570426561
  lv_style_const_prop_t_570426574 = struct_lv_style_const_prop_t_570426573 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:314:3
  struct_lv_style_t_v_p_t {.union, bycopy.} = object
    value1*: lv_style_value_t_570426561
    values_and_props*: ptr uint8
    const_props*: ptr lv_style_const_prop_t_570426575
  struct_lv_style_t_570426576 {.pure, inheritable, bycopy.} = object
    v_p*: struct_lv_style_t_v_p_t ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:319:9
    prop1*: uint16
    has_group*: uint8
    prop_cnt*: uint8
  lv_style_t_570426578 = struct_lv_style_t_570426577 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:336:3
  lv_img_cf_t_570426580 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:105:17
  struct_lv_img_header_t_570426582 {.pure, inheritable, bycopy.} = object
    cf* {.bitsize: 5'i64.}: uint32 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:126:9
    always_zero* {.bitsize: 3'i64.}: uint32
    reserved* {.bitsize: 2'i64.}: uint32
    w* {.bitsize: 11'i64.}: uint32
    h* {.bitsize: 11'i64.}: uint32
  lv_img_header_t_570426584 = struct_lv_img_header_t_570426583 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:136:3
  struct_lv_img_dsc_t_570426586 {.pure, inheritable, bycopy.} = object
    header*: lv_img_header_t_570426585 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:141:9
    data_size*: uint32
    data*: ptr uint8
  lv_img_dsc_t_570426588 = struct_lv_img_dsc_t_570426587 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:145:3
  lv_fs_res_t_570426590 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:49:17
  lv_fs_mode_t_570426592 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:58:17
  lv_fs_whence_t_570426596 = enum_lv_fs_whence_t_570426595 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:67:3
  struct_lv_fs_drv_t_570426598 {.pure, inheritable, bycopy.} = object
    letter*: cschar          ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:69:16
    cache_size*: uint16
    ready_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599): bool {.cdecl.}
    open_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: cstring;
                    a2: lv_fs_mode_t_570426593): pointer {.cdecl.}
    close_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer): lv_fs_res_t_570426591 {.
        cdecl.}
    read_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer;
                    a2: pointer; a3: uint32; a4: ptr uint32): lv_fs_res_t_570426591 {.
        cdecl.}
    write_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer;
                     a2: pointer; a3: uint32; a4: ptr uint32): lv_fs_res_t_570426591 {.
        cdecl.}
    seek_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer;
                    a2: uint32; a3: lv_fs_whence_t_570426597): lv_fs_res_t_570426591 {.
        cdecl.}
    tell_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer;
                    a2: ptr uint32): lv_fs_res_t_570426591 {.cdecl.}
    dir_open_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: cstring): pointer {.
        cdecl.}
    dir_read_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer;
                        a2: cstring): lv_fs_res_t_570426591 {.cdecl.}
    dir_close_cb*: proc (a0: ptr struct_lv_fs_drv_t_570426599; a1: pointer): lv_fs_res_t_570426591 {.
        cdecl.}
    user_data*: pointer
  lv_fs_drv_t_570426600 = struct_lv_fs_drv_t_570426599 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:88:3
  struct_lv_fs_file_cache_t_570426602 {.pure, inheritable, bycopy.} = object
    start*: uint32           ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:90:9
    end_field*: uint32
    file_position*: uint32
    buffer*: pointer
  lv_fs_file_cache_t_570426604 = struct_lv_fs_file_cache_t_570426603 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:95:3
  struct_lv_fs_file_t_570426606 {.pure, inheritable, bycopy.} = object
    file_d*: pointer         ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:97:9
    drv*: ptr lv_fs_drv_t_570426601
    cache*: ptr lv_fs_file_cache_t_570426605
  lv_fs_file_t_570426608 = struct_lv_fs_file_t_570426607 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:101:3
  struct_lv_fs_dir_t_570426610 {.pure, inheritable, bycopy.} = object
    dir_d*: pointer          ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:103:9
    drv*: ptr lv_fs_drv_t_570426601
  lv_fs_dir_t_570426612 = struct_lv_fs_dir_t_570426611 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:106:3
  lv_img_src_t_570426614 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:41:17
  lv_img_decoder_info_f_t_570426616 = proc (a0: ptr struct_lv_img_decoder_t_570426619;
      a1: pointer; a2: ptr lv_img_header_t_570426585): lv_res_t_570426407 {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:54:20
  struct_lv_img_decoder_t_570426618 {.pure, inheritable, bycopy.} = object
    info_cb*: lv_img_decoder_info_f_t_570426617 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:86:16
    open_cb*: lv_img_decoder_open_f_t_570426621
    read_line_cb*: lv_img_decoder_read_line_f_t_570426625
    close_cb*: lv_img_decoder_close_f_t_570426627
    user_data*: pointer
  lv_img_decoder_open_f_t_570426620 = proc (a0: ptr struct_lv_img_decoder_t_570426619;
      a1: ptr struct_lv_img_decoder_dsc_t_570426623): lv_res_t_570426407 {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:62:20
  struct_lv_img_decoder_dsc_t_570426622 {.pure, inheritable, bycopy.} = object
    decoder*: ptr lv_img_decoder_t_570426629 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:99:16
    src*: pointer
    color*: lv_color_t_570426405
    frame_id*: int32
    src_type*: lv_img_src_t_570426615
    header*: lv_img_header_t_570426585
    img_data*: ptr uint8
    time_to_open*: uint32
    error_msg*: cstring
    user_data*: pointer
  lv_img_decoder_read_line_f_t_570426624 = proc (
      a0: ptr struct_lv_img_decoder_t_570426619;
      a1: ptr struct_lv_img_decoder_dsc_t_570426623; a2: lv_coord_t_570426467;
      a3: lv_coord_t_570426467; a4: lv_coord_t_570426467; a5: ptr uint8): lv_res_t_570426407 {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:75:20
  lv_img_decoder_close_f_t_570426626 = proc (a0: ptr struct_lv_img_decoder_t_570426619;
      a1: ptr struct_lv_img_decoder_dsc_t_570426623): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:83:16
  lv_img_decoder_t_570426628 = struct_lv_img_decoder_t_570426619 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:95:3
  lv_img_decoder_dsc_t_570426630 = struct_lv_img_decoder_dsc_t_570426623 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_decoder.h:132:3
  struct_lv_img_cache_entry_t_570426632 {.pure, inheritable, bycopy.} = object
    dec_dsc*: lv_img_decoder_dsc_t_570426631 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_cache.h:31:9
    life*: int32
  internal_lv_img_cache_entry_t_570426634 = struct_lv_img_cache_entry_t_570426633 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_cache.h:38:3
  lv_layout_update_cb_t_570426636 = proc (a0: ptr struct_lv_obj_t_570426639;
      a1: pointer): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/../../core/lv_obj_pos.h:27:16
  struct_lv_obj_t_570426638 {.pure, inheritable, bycopy.} = object
    class_p*: ptr lv_obj_class_t_570426849 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:174:16
    parent*: ptr struct_lv_obj_t_570426639
    spec_attr*: ptr internal_lv_obj_spec_attr_t_570426881
    styles*: ptr internal_lv_obj_style_t_570426817
    user_data*: pointer
    coords*: lv_area_t_570426475
    flags*: lv_obj_flag_t_570426793
    state*: lv_state_t_570426789
    layout_inv* {.bitsize: 1'i64.}: uint16
    readjust_scroll_after_layout* {.bitsize: 1'i64.}: uint16
    scr_layout_inv* {.bitsize: 1'i64.}: uint16
    skip_trans* {.bitsize: 1'i64.}: uint16
    style_cnt* {.bitsize: 6'i64.}: uint16
    h_layout* {.bitsize: 1'i64.}: uint16
    w_layout* {.bitsize: 1'i64.}: uint16
    being_deleted* {.bitsize: 1'i64.}: uint16
  struct_lv_layout_dsc_t_570426640 {.pure, inheritable, bycopy.} = object
    cb*: lv_layout_update_cb_t_570426637 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/../../core/lv_obj_pos.h:28:9
    user_data*: pointer
  lv_layout_dsc_t_570426642 = struct_lv_layout_dsc_t_570426641 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/../../core/lv_obj_pos.h:31:3
  lv_grad_color_t_570426644 = lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/lv_draw_sw_gradient.h:34:20
  struct_lv_gradient_cache_t_570426646 {.pure, inheritable, bycopy.} = object
    key*: uint32             ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/lv_draw_sw_gradient.h:40:16
    life* {.bitsize: 30'i64.}: uint32
    filled* {.bitsize: 1'i64.}: uint32
    not_cached* {.bitsize: 1'i64.}: uint32
    map*: ptr lv_color_t_570426405
    alloc_size*: lv_coord_t_570426467
    size*: lv_coord_t_570426467
  lv_grad_t_570426648 = struct_lv_gradient_cache_t_570426647 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/lv_draw_sw_gradient.h:60:3
  struct_lv_draw_rect_dsc_t_570426650 {.pure, inheritable, bycopy.} = object
    radius*: lv_coord_t_570426467 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_rect.h:32:9
    blend_mode*: lv_blend_mode_t_570426541
    bg_opa*: lv_opa_t_570426521
    bg_color*: lv_color_t_570426405
    bg_grad*: lv_grad_dsc_t_570426557
    bg_img_src*: pointer
    bg_img_symbol_font*: pointer
    bg_img_recolor*: lv_color_t_570426405
    bg_img_opa*: lv_opa_t_570426521
    bg_img_recolor_opa*: lv_opa_t_570426521
    bg_img_tiled*: uint8
    border_color*: lv_color_t_570426405
    border_width*: lv_coord_t_570426467
    border_opa*: lv_opa_t_570426521
    border_post* {.bitsize: 1'i64.}: uint8
    border_side* {.bitsize: 5'i64.}: lv_border_side_t_570426545
    outline_color*: lv_color_t_570426405
    outline_width*: lv_coord_t_570426467
    outline_pad*: lv_coord_t_570426467
    outline_opa*: lv_opa_t_570426521
    shadow_color*: lv_color_t_570426405
    shadow_width*: lv_coord_t_570426467
    shadow_ofs_x*: lv_coord_t_570426467
    shadow_ofs_y*: lv_coord_t_570426467
    shadow_spread*: lv_coord_t_570426467
    shadow_opa*: lv_opa_t_570426521
  lv_draw_rect_dsc_t_570426652 = struct_lv_draw_rect_dsc_t_570426651 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_rect.h:69:3
  struct_lv_draw_ctx_t_570426654 {.pure, inheritable, bycopy.} = object
    buf*: pointer            ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw.h:59:16
    buf_area*: ptr lv_area_t_570426475
    clip_area*: ptr lv_area_t_570426475
    init_buf*: proc (a0: ptr struct_lv_draw_ctx_t_570426655): void {.cdecl.}
    draw_rect*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                      a1: ptr lv_draw_rect_dsc_t_570426653; a2: ptr lv_area_t_570426475): void {.
        cdecl.}
    draw_arc*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                     a1: ptr lv_draw_arc_dsc_t_570426675; a2: ptr lv_point_t_570426471;
                     a3: uint16; a4: uint16; a5: uint16): void {.cdecl.}
    draw_img_decoded*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                             a1: ptr lv_draw_img_dsc_t_570426667;
                             a2: ptr lv_area_t_570426475; a3: ptr uint8;
                             a4: lv_img_cf_t_570426581): void {.cdecl.}
    draw_img*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                     a1: ptr lv_draw_img_dsc_t_570426667; a2: ptr lv_area_t_570426475;
                     a3: pointer): lv_res_t_570426407 {.cdecl.}
    draw_letter*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                        a1: ptr lv_draw_label_dsc_t_570426659;
                        a2: ptr lv_point_t_570426471; a3: uint32): void {.cdecl.}
    draw_line*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                      a1: ptr lv_draw_line_dsc_t_570426671; a2: ptr lv_point_t_570426471;
                      a3: ptr lv_point_t_570426471): void {.cdecl.}
    draw_polygon*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                         a1: ptr lv_draw_rect_dsc_t_570426653;
                         a2: ptr lv_point_t_570426471; a3: uint16): void {.cdecl.}
    draw_transform*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                           a1: ptr lv_area_t_570426475; a2: pointer;
                           a3: lv_coord_t_570426467; a4: lv_coord_t_570426467;
                           a5: lv_coord_t_570426467; a6: ptr lv_draw_img_dsc_t_570426667;
                           a7: lv_img_cf_t_570426581; a8: ptr lv_color_t_570426405;
                           a9: ptr lv_opa_t_570426521): void {.cdecl.}
    draw_bg*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                    a1: ptr lv_draw_rect_dsc_t_570426653; a2: ptr lv_area_t_570426475): void {.
        cdecl.}
    wait_for_finish*: proc (a0: ptr struct_lv_draw_ctx_t_570426655): void {.
        cdecl.}
    buffer_copy*: proc (a0: ptr struct_lv_draw_ctx_t_570426655; a1: pointer;
                        a2: lv_coord_t_570426467; a3: ptr lv_area_t_570426475;
                        a4: pointer; a5: lv_coord_t_570426467; a6: ptr lv_area_t_570426475): void {.
        cdecl.}
    layer_init*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                       a1: ptr struct_lv_draw_layer_ctx_t_570426729;
                       a2: lv_draw_layer_flags_t_570426727): ptr struct_lv_draw_layer_ctx_t_570426729 {.
        cdecl.}
    layer_adjust*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                         a1: ptr struct_lv_draw_layer_ctx_t_570426729;
                         a2: lv_draw_layer_flags_t_570426727): void {.cdecl.}
    layer_blend*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                        a1: ptr struct_lv_draw_layer_ctx_t_570426729;
                        a2: ptr lv_draw_img_dsc_t_570426667): void {.cdecl.}
    layer_destroy*: proc (a0: ptr struct_lv_draw_ctx_t_570426655;
                          a1: ptr lv_draw_layer_ctx_t_570426735): void {.cdecl.}
    layer_instance_size*: csize_t
    user_data*: pointer
  struct_lv_draw_label_dsc_t_570426656 {.pure, inheritable, bycopy.} = object
    font*: ptr lv_font_t_570426497 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_label.h:30:9
    sel_start*: uint32
    sel_end*: uint32
    color*: lv_color_t_570426405
    sel_color*: lv_color_t_570426405
    sel_bg_color*: lv_color_t_570426405
    line_space*: lv_coord_t_570426467
    letter_space*: lv_coord_t_570426467
    ofs_x*: lv_coord_t_570426467
    ofs_y*: lv_coord_t_570426467
    opa*: lv_opa_t_570426521
    bidi_dir*: lv_base_dir_t_570426539
    align*: lv_text_align_t_570426537
    flag*: lv_text_flag_t_570426533
    decor* {.bitsize: 3'i64.}: lv_text_decor_t_570426543
    blend_mode* {.bitsize: 3'i64.}: lv_blend_mode_t_570426541
  lv_draw_label_dsc_t_570426658 = struct_lv_draw_label_dsc_t_570426657 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_label.h:47:3
  struct_lv_draw_label_hint_t_570426660 {.pure, inheritable, bycopy.} = object
    line_start*: int32       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_label.h:54:16
    y*: int32
    coord_y*: int32
  lv_draw_label_hint_t_570426662 = struct_lv_draw_label_hint_t_570426661 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_label.h:64:3
  struct_lv_draw_img_dsc_t_570426664 {.pure, inheritable, bycopy.} = object
    angle*: int16            ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_img.h:32:9
    zoom*: uint16
    pivot*: lv_point_t_570426471
    recolor*: lv_color_t_570426405
    recolor_opa*: lv_opa_t_570426521
    opa*: lv_opa_t_570426521
    blend_mode* {.bitsize: 4'i64.}: lv_blend_mode_t_570426541
    frame_id*: int32
    antialias* {.bitsize: 1'i64.}: uint8
  lv_draw_img_dsc_t_570426666 = struct_lv_draw_img_dsc_t_570426665 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_img.h:46:3
  struct_lv_draw_line_dsc_t_570426668 {.pure, inheritable, bycopy.} = object
    color*: lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_line.h:28:9
    width*: lv_coord_t_570426467
    dash_width*: lv_coord_t_570426467
    dash_gap*: lv_coord_t_570426467
    opa*: lv_opa_t_570426521
    blend_mode* {.bitsize: 2'i64.}: lv_blend_mode_t_570426541
    round_start* {.bitsize: 1'i64.}: uint8
    round_end* {.bitsize: 1'i64.}: uint8
    raw_end* {.bitsize: 1'i64.}: uint8
  lv_draw_line_dsc_t_570426670 = struct_lv_draw_line_dsc_t_570426669 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_line.h:38:3
  struct_lv_draw_arc_dsc_t_570426672 {.pure, inheritable, bycopy.} = object
    color*: lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_arc.h:28:9
    width*: lv_coord_t_570426467
    start_angle*: uint16
    end_angle*: uint16
    img_src*: pointer
    opa*: lv_opa_t_570426521
    blend_mode* {.bitsize: 2'i64.}: lv_blend_mode_t_570426541
    rounded* {.bitsize: 1'i64.}: uint8
  lv_draw_arc_dsc_t_570426674 = struct_lv_draw_arc_dsc_t_570426673 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_arc.h:37:3
  lv_draw_mask_res_t_570426676 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:43:17
  struct_lv_draw_mask_saved_t_570426678 {.pure, inheritable, bycopy.} = object
    param*: pointer          ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:45:9
    custom_id*: pointer
  internal_lv_draw_mask_saved_t_570426680 = struct_lv_draw_mask_saved_t_570426679 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:48:3
  internal_lv_draw_mask_saved_arr_t_570426682 = array[16'i64,
      internal_lv_draw_mask_saved_t_570426681] ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:50:31
  lv_draw_mask_type_t_570426684 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:79:17
  lv_draw_mask_xcb_t_570426686 = proc (a0: ptr lv_opa_t_570426521;
                                       a1: lv_coord_t_570426467; a2: lv_coord_t_570426467;
                                       a3: lv_coord_t_570426467; a4: pointer): lv_draw_mask_res_t_570426677 {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:92:30
  lv_draw_mask_line_side_t_570426688 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:96:17
  struct_lv_draw_mask_common_dsc_t_570426690 {.pure, inheritable, bycopy.} = object
    cb*: lv_draw_mask_xcb_t_570426687 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:98:9
    type_field*: lv_draw_mask_type_t_570426685
  internal_lv_draw_mask_common_dsc_t_570426692 = struct_lv_draw_mask_common_dsc_t_570426691 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:101:3
  struct_lv_draw_mask_line_param_t_cfg_t {.pure, inheritable, bycopy.} = object
    p1*: lv_point_t_570426471
    p2*: lv_point_t_570426471
    side* {.bitsize: 2'i64.}: lv_draw_mask_line_side_t_570426689
  struct_lv_draw_mask_line_param_t_570426694 {.pure, inheritable, bycopy.} = object
    dsc*: internal_lv_draw_mask_common_dsc_t_570426693 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:103:9
    cfg*: struct_lv_draw_mask_line_param_t_cfg_t
    origo*: lv_point_t_570426471
    xy_steep*: int32
    yx_steep*: int32
    steep*: int32
    spx*: int32
    flat* {.bitsize: 1'i64.}: uint8
    inv* {.bitsize: 1'i64.}: uint8
  lv_draw_mask_line_param_t_570426696 = struct_lv_draw_mask_line_param_t_570426695 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:139:3
  struct_lv_draw_mask_angle_param_t_cfg_t {.pure, inheritable, bycopy.} = object
    vertex_p*: lv_point_t_570426471
    start_angle*: lv_coord_t_570426467
    end_angle*: lv_coord_t_570426467
  struct_lv_draw_mask_angle_param_t_570426698 {.pure, inheritable, bycopy.} = object
    dsc*: internal_lv_draw_mask_common_dsc_t_570426693 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:141:9
    cfg*: struct_lv_draw_mask_angle_param_t_cfg_t
    start_line*: lv_draw_mask_line_param_t_570426697
    end_line*: lv_draw_mask_line_param_t_570426697
    delta_deg*: uint16
  lv_draw_mask_angle_param_t_570426700 = struct_lv_draw_mask_angle_param_t_570426699 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:154:3
  struct_lv_draw_mask_radius_circle_dsc_t_570426702 {.pure, inheritable, bycopy.} = object
    buf*: ptr uint8          ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:156:9
    cir_opa*: ptr lv_opa_t_570426521
    x_start_on_y*: ptr uint16
    opa_start_on_y*: ptr uint16
    life*: int32
    used_cnt*: uint32
    radius*: lv_coord_t_570426467
  internal_lv_draw_mask_radius_circle_dsc_t_570426704 = struct_lv_draw_mask_radius_circle_dsc_t_570426703 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:164:3
  internal_lv_draw_mask_radius_circle_dsc_arr_t_570426706 = array[4'i64,
      internal_lv_draw_mask_radius_circle_dsc_t_570426705] ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:166:43
  struct_lv_draw_mask_radius_param_t_cfg_t {.pure, inheritable, bycopy.} = object
    rect*: lv_area_t_570426475
    radius*: lv_coord_t_570426467
    outer* {.bitsize: 1'i64.}: uint8
  struct_lv_draw_mask_radius_param_t_570426708 {.pure, inheritable, bycopy.} = object
    dsc*: internal_lv_draw_mask_common_dsc_t_570426693 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:168:9
    cfg*: struct_lv_draw_mask_radius_param_t_cfg_t
    circle*: ptr internal_lv_draw_mask_radius_circle_dsc_t_570426705
  lv_draw_mask_radius_param_t_570426710 = struct_lv_draw_mask_radius_param_t_570426709 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:180:3
  struct_lv_draw_mask_fade_param_t_cfg_t {.pure, inheritable, bycopy.} = object
    coords*: lv_area_t_570426475
    y_top*: lv_coord_t_570426467
    y_bottom*: lv_coord_t_570426467
    opa_top*: lv_opa_t_570426521
    opa_bottom*: lv_opa_t_570426521
  struct_lv_draw_mask_fade_param_t_570426712 {.pure, inheritable, bycopy.} = object
    dsc*: internal_lv_draw_mask_common_dsc_t_570426693 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:183:9
    cfg*: struct_lv_draw_mask_fade_param_t_cfg_t
  lv_draw_mask_fade_param_t_570426714 = struct_lv_draw_mask_fade_param_t_570426713 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:195:3
  struct_lv_draw_mask_map_param_t_cfg_t {.pure, inheritable, bycopy.} = object
    coords*: lv_area_t_570426475
    map*: ptr lv_opa_t_570426521
  struct_lv_draw_mask_map_param_t_570426716 {.pure, inheritable, bycopy.} = object
    dsc*: internal_lv_draw_mask_common_dsc_t_570426693 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:198:16
    cfg*: struct_lv_draw_mask_map_param_t_cfg_t
  lv_draw_mask_map_param_t_570426718 = struct_lv_draw_mask_map_param_t_570426717 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:206:3
  struct_lv_draw_mask_polygon_param_t_cfg_t {.pure, inheritable, bycopy.} = object
    points*: ptr lv_point_t_570426471
    point_cnt*: uint16
  struct_lv_draw_mask_polygon_param_t_570426720 {.pure, inheritable, bycopy.} = object
    dsc*: internal_lv_draw_mask_common_dsc_t_570426693 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:208:9
    cfg*: struct_lv_draw_mask_polygon_param_t_cfg_t
  lv_draw_mask_polygon_param_t_570426722 = struct_lv_draw_mask_polygon_param_t_570426721 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:216:3
  lv_draw_layer_flags_t_570426726 = enum_lv_draw_layer_flags_t_570426725 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_layer.h:32:3
  struct_lv_draw_layer_ctx_t_original_t {.pure, inheritable, bycopy.} = object
    clip_area*: ptr lv_area_t_570426475
    buf_area*: ptr lv_area_t_570426475
    buf*: pointer
    screen_transp*: bool
  struct_lv_draw_layer_ctx_t_570426728 {.pure, inheritable, bycopy.} = object
    area_full*: lv_area_t_570426475 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw.h:45:16
    area_act*: lv_area_t_570426475
    max_row_with_alpha*: lv_coord_t_570426467
    max_row_with_no_alpha*: lv_coord_t_570426467
    buf*: pointer
    original*: struct_lv_draw_layer_ctx_t_original_t
  struct_lv_draw_mask_t_570426730 {.pure, inheritable, bycopy.} = object
    user_data*: pointer      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw.h:41:9
  lv_draw_mask_t_570426732 = struct_lv_draw_mask_t_570426731 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw.h:43:3
  lv_draw_layer_ctx_t_570426734 = struct_lv_draw_layer_ctx_t_570426729 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw.h:57:3
  lv_draw_ctx_t_570426736 = struct_lv_draw_ctx_t_570426655 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw.h:192:3
  lv_ll_node_t_570426738 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../misc/lv_ll.h:29:17
  struct_lv_ll_t_570426740 {.pure, inheritable, bycopy.} = object
    n_size*: uint32          ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../misc/lv_ll.h:32:9
    head*: ptr lv_ll_node_t_570426739
    tail*: ptr lv_ll_node_t_570426739
  lv_ll_t_570426742 = struct_lv_ll_t_570426741 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../misc/lv_ll.h:36:3
  struct_lv_disp_draw_buf_t_570426744 {.pure, inheritable, bycopy.} = object
    buf1*: pointer           ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:51:16
    buf2*: pointer
    buf_act*: pointer
    size*: uint32
    flushing*: cint
    flushing_last*: cint
    last_area* {.bitsize: 1'i64.}: uint32
    last_part* {.bitsize: 1'i64.}: uint32
  lv_disp_draw_buf_t_570426746 = struct_lv_disp_draw_buf_t_570426745 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:64:3
  lv_disp_rot_t_570426750 = enum_lv_disp_rot_t_570426749 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:71:3
  struct_lv_disp_drv_t_570426752 {.pure, inheritable, bycopy.} = object
    hor_res*: lv_coord_t_570426467 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:78:16
    ver_res*: lv_coord_t_570426467
    physical_hor_res*: lv_coord_t_570426467
    physical_ver_res*: lv_coord_t_570426467
    offset_x*: lv_coord_t_570426467
    offset_y*: lv_coord_t_570426467
    draw_buf*: ptr lv_disp_draw_buf_t_570426747
    direct_mode* {.bitsize: 1'i64.}: uint32
    full_refresh* {.bitsize: 1'i64.}: uint32
    sw_rotate* {.bitsize: 1'i64.}: uint32
    antialiasing* {.bitsize: 1'i64.}: uint32
    rotated* {.bitsize: 2'i64.}: uint32
    screen_transp* {.bitsize: 1'i64.}: uint32
    dpi* {.bitsize: 10'i64.}: uint32
    flush_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753; a1: ptr lv_area_t_570426475;
                     a2: ptr lv_color_t_570426405): void {.cdecl.}
    rounder_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753; a1: ptr lv_area_t_570426475): void {.
        cdecl.}
    set_px_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753; a1: ptr uint8;
                      a2: lv_coord_t_570426467; a3: lv_coord_t_570426467;
                      a4: lv_coord_t_570426467; a5: lv_color_t_570426405;
                      a6: lv_opa_t_570426521): void {.cdecl.}
    clear_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753; a1: ptr uint8;
                     a2: uint32): void {.cdecl.}
    monitor_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753; a1: uint32;
                       a2: uint32): void {.cdecl.}
    wait_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753): void {.cdecl.}
    clean_dcache_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753): void {.
        cdecl.}
    drv_update_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753): void {.cdecl.}
    render_start_cb*: proc (a0: ptr struct_lv_disp_drv_t_570426753): void {.
        cdecl.}
    color_chroma_key*: lv_color_t_570426405
    draw_ctx*: ptr lv_draw_ctx_t_570426737
    draw_ctx_init*: proc (a0: ptr struct_lv_disp_drv_t_570426753;
                          a1: ptr lv_draw_ctx_t_570426737): void {.cdecl.}
    draw_ctx_deinit*: proc (a0: ptr struct_lv_disp_drv_t_570426753;
                            a1: ptr lv_draw_ctx_t_570426737): void {.cdecl.}
    draw_ctx_size*: csize_t
    user_data*: pointer
  lv_disp_drv_t_570426754 = struct_lv_disp_drv_t_570426753 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:153:3
  struct_lv_disp_t_570426756 {.pure, inheritable, bycopy.} = object
    driver*: ptr struct_lv_disp_drv_t_570426753 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:159:16
    refr_timer*: ptr lv_timer_t_570426419
    theme*: ptr struct_lv_theme_t_570426759
    screens*: ptr ptr struct_lv_obj_t_570426639
    act_scr*: ptr struct_lv_obj_t_570426639
    prev_scr*: ptr struct_lv_obj_t_570426639
    scr_to_load*: ptr struct_lv_obj_t_570426639
    top_layer*: ptr struct_lv_obj_t_570426639
    sys_layer*: ptr struct_lv_obj_t_570426639
    screen_cnt*: uint32
    draw_prev_over_act* {.bitsize: 1'i64.}: uint8
    del_prev* {.bitsize: 1'i64.}: uint8
    rendering_in_progress* {.bitsize: 1'i64.}: uint8
    bg_opa*: lv_opa_t_570426521
    bg_color*: lv_color_t_570426405
    bg_img*: pointer
    inv_areas*: array[32'i64, lv_area_t_570426475]
    inv_area_joined*: array[32'i64, uint8]
    inv_p*: uint16
    inv_en_cnt*: int32
    sync_areas*: lv_ll_t_570426743
    last_activity_time*: uint32
  struct_lv_theme_t_570426758 {.pure, inheritable, bycopy.} = object
    apply_cb*: lv_theme_apply_cb_t_570426885 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_theme.h:31:16
    parent*: ptr struct_lv_theme_t_570426759
    user_data*: pointer
    disp*: ptr struct_lv_disp_t_570426757
    color_primary*: lv_color_t_570426405
    color_secondary*: lv_color_t_570426405
    font_small*: ptr lv_font_t_570426497
    font_normal*: ptr lv_font_t_570426497
    font_large*: ptr lv_font_t_570426497
    flags*: uint32
  lv_disp_t_570426760 = struct_lv_disp_t_570426757 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:196:3
  lv_indev_type_t_570426764 = enum_lv_indev_type_t_570426763 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:68:3
  lv_indev_state_t_570426768 = enum_lv_indev_state_t_570426767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:74:3
  struct_lv_indev_data_t_570426770 {.pure, inheritable, bycopy.} = object
    point*: lv_point_t_570426471 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:77:9
    key*: uint32
    btn_id*: uint32
    enc_diff*: int16
    state*: lv_indev_state_t_570426769
    continue_reading*: bool
  lv_indev_data_t_570426772 = struct_lv_indev_data_t_570426771 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:85:3
  struct_lv_indev_drv_t_570426774 {.pure, inheritable, bycopy.} = object
    type_field*: lv_indev_type_t_570426765 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:88:16
    read_cb*: proc (a0: ptr struct_lv_indev_drv_t_570426775;
                    a1: ptr lv_indev_data_t_570426773): void {.cdecl.}
    feedback_cb*: proc (a0: ptr struct_lv_indev_drv_t_570426775; a1: uint8): void {.
        cdecl.}
    user_data*: pointer
    disp*: ptr struct_lv_disp_t_570426757
    read_timer*: ptr lv_timer_t_570426419
    scroll_limit*: uint8
    scroll_throw*: uint8
    gesture_min_velocity*: uint8
    gesture_limit*: uint8
    long_press_time*: uint16
    long_press_repeat_time*: uint16
  lv_indev_drv_t_570426776 = struct_lv_indev_drv_t_570426775 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:127:3
  struct_lv_indev_proc_t_types_t_pointer_t {.pure, inheritable, bycopy.} = object
    act_point*: lv_point_t_570426471
    indev_point*: lv_point_t_570426471
    last_point*: lv_point_t_570426471
    last_raw_point*: lv_point_t_570426471
    vect*: lv_point_t_570426471
    scroll_sum*: lv_point_t_570426471
    scroll_throw_vect*: lv_point_t_570426471
    scroll_throw_vect_ori*: lv_point_t_570426471
    act_obj*: ptr struct_lv_obj_t_570426639
    last_obj*: ptr struct_lv_obj_t_570426639
    scroll_obj*: ptr struct_lv_obj_t_570426639
    last_pressed*: ptr struct_lv_obj_t_570426639
    scroll_area*: lv_area_t_570426475
    gesture_sum*: lv_point_t_570426471
    scroll_dir* {.bitsize: 4'i64.}: lv_dir_t_570426479
    gesture_dir* {.bitsize: 4'i64.}: lv_dir_t_570426479
    gesture_sent* {.bitsize: 1'i64.}: uint8
  struct_lv_indev_proc_t_types_t_keypad_t {.pure, inheritable, bycopy.} = object
    last_state*: lv_indev_state_t_570426769
    last_key*: uint32
  struct_lv_indev_proc_t_types_t {.union, bycopy.} = object
    pointer*: struct_lv_indev_proc_t_types_t_pointer_t
    keypad*: struct_lv_indev_proc_t_types_t_keypad_t
  struct_lv_indev_proc_t_570426778 {.pure, inheritable, bycopy.} = object
    state*: lv_indev_state_t_570426769 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:132:16
    long_pr_sent* {.bitsize: 1'i64.}: uint8
    reset_query* {.bitsize: 1'i64.}: uint8
    disabled* {.bitsize: 1'i64.}: uint8
    wait_until_release* {.bitsize: 1'i64.}: uint8
    types*: struct_lv_indev_proc_t_types_t
    pr_timestamp*: uint32
    longpr_rep_timestamp*: uint32
  internal_lv_indev_proc_t_570426780 = struct_lv_indev_proc_t_570426779 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:172:3
  struct_lv_indev_t_570426782 {.pure, inheritable, bycopy.} = object
    driver*: ptr struct_lv_indev_drv_t_570426775 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:176:16
    proc_field*: internal_lv_indev_proc_t_570426781
    cursor*: ptr struct_lv_obj_t_570426639
    group*: ptr struct_lv_group_t_570426785
    btn_points*: ptr lv_point_t_570426471
  struct_lv_group_t_570426784 {.pure, inheritable, bycopy.} = object
    obj_ll*: lv_ll_t_570426743 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_group.h:59:16
    obj_focus*: ptr ptr struct_lv_obj_t_570426639
    focus_cb*: lv_group_focus_cb_t_570426869
    edge_cb*: lv_group_edge_cb_t_570426871
    user_data*: pointer
    frozen* {.bitsize: 1'i64.}: uint8
    editing* {.bitsize: 1'i64.}: uint8
    refocus_policy* {.bitsize: 1'i64.}: uint8
    wrap* {.bitsize: 1'i64.}: uint8
  lv_indev_t_570426786 = struct_lv_indev_t_570426783 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:183:3
  lv_state_t_570426788 = uint16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:60:18
  lv_part_t_570426790 = uint32 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:83:18
  lv_obj_flag_t_570426792 = uint32 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:125:18
  lv_obj_draw_part_type_t_570426796 = enum_lv_obj_draw_part_type_t_570426795 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:135:3
  lv_obj_tree_walk_res_t_570426800 = enum_lv_obj_tree_walk_res_t_570426799 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_tree.h:35:3
  lv_obj_tree_walk_cb_t_570426802 = proc (a0: ptr struct_lv_obj_t_570426639;
      a1: pointer): lv_obj_tree_walk_res_t_570426801 {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_tree.h:37:34
  lv_scrollbar_mode_t_570426804 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_scroll.h:38:17
  lv_scroll_snap_t_570426806 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_scroll.h:48:17
  internal_lv_style_state_cmp_t_570426810 = enum_lv_style_state_cmp_t_570426809 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_style.h:35:3
  lv_style_selector_t_570426812 = uint32 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_style.h:37:18
  struct_lv_obj_style_t_570426814 {.pure, inheritable, bycopy.} = object
    style*: ptr lv_style_t_570426579 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_style.h:39:9
    selector* {.bitsize: 24'i64.}: uint32
    is_local* {.bitsize: 1'i64.}: uint32
    is_trans* {.bitsize: 1'i64.}: uint32
  internal_lv_obj_style_t_570426816 = struct_lv_obj_style_t_570426815 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_style.h:44:3
  struct_lv_obj_style_transition_dsc_t_570426818 {.pure, inheritable, bycopy.} = object
    time*: uint16            ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_style.h:46:9
    delay*: uint16
    selector*: lv_style_selector_t_570426813
    prop*: lv_style_prop_t_570426565
    path_cb*: lv_anim_path_cb_t_570426441
    user_data*: pointer
  internal_lv_obj_style_transition_dsc_t_570426820 = struct_lv_obj_style_transition_dsc_t_570426819 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_style.h:55:3
  lv_cover_res_t_570426824 = enum_lv_cover_res_t_570426823 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_draw.h:34:3
  lv_layer_type_t_570426828 = enum_lv_layer_type_t_570426827 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_draw.h:40:3
  struct_lv_obj_draw_part_dsc_t_570426830 {.pure, inheritable, bycopy.} = object
    draw_ctx*: ptr lv_draw_ctx_t_570426737 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_draw.h:42:9
    class_p*: ptr struct_lv_obj_class_t_570426833
    type_field*: uint32
    draw_area*: ptr lv_area_t_570426475
    rect_dsc*: ptr lv_draw_rect_dsc_t_570426653
    label_dsc*: ptr lv_draw_label_dsc_t_570426659
    line_dsc*: ptr lv_draw_line_dsc_t_570426671
    img_dsc*: ptr lv_draw_img_dsc_t_570426667
    arc_dsc*: ptr lv_draw_arc_dsc_t_570426675
    p1*: ptr lv_point_t_570426471
    p2*: ptr lv_point_t_570426471
    text*: cstring
    text_length*: uint32
    part*: uint32
    id*: uint32
    radius*: lv_coord_t_570426467
    value*: int32
    sub_part_ptr*: pointer
  struct_lv_obj_class_t_570426832 {.pure, inheritable, bycopy.} = object
    base_class*: ptr struct_lv_obj_class_t_570426833 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_class.h:49:16
    constructor_cb*: proc (a0: ptr struct_lv_obj_class_t_570426833;
                           a1: ptr struct_lv_obj_t_570426639): void {.cdecl.}
    destructor_cb*: proc (a0: ptr struct_lv_obj_class_t_570426833;
                          a1: ptr struct_lv_obj_t_570426639): void {.cdecl.}
    user_data*: pointer
    event_cb*: proc (a0: ptr struct_lv_obj_class_t_570426833;
                     a1: ptr struct_lv_event_t_570426847): void {.cdecl.}
    width_def*: lv_coord_t_570426467
    height_def*: lv_coord_t_570426467
    editable* {.bitsize: 2'i64.}: uint32
    group_def* {.bitsize: 2'i64.}: uint32
    instance_size* {.bitsize: 16'i64.}: uint32
  lv_obj_draw_part_dsc_t_570426834 = struct_lv_obj_draw_part_dsc_t_570426831 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_draw.h:67:3
  lv_obj_class_editable_t_570426838 = enum_lv_obj_class_editable_t_570426837 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_class.h:36:3
  lv_obj_class_group_def_t_570426842 = enum_lv_obj_class_group_def_t_570426841 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_class.h:42:3
  lv_obj_class_event_cb_t_570426844 = proc (a0: ptr struct_lv_obj_class_t_570426833;
      a1: ptr struct_lv_event_t_570426847): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_class.h:44:16
  struct_lv_event_t_570426846 {.pure, inheritable, bycopy.} = object
    target*: ptr struct_lv_obj_t_570426639 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:94:16
    current_target*: ptr struct_lv_obj_t_570426639
    code*: lv_event_code_t_570426853
    user_data*: pointer
    param*: pointer
    prev*: ptr struct_lv_event_t_570426847
    deleted* {.bitsize: 1'i64.}: uint8
    stop_processing* {.bitsize: 1'i64.}: uint8
    stop_bubbling* {.bitsize: 1'i64.}: uint8
  lv_obj_class_t_570426848 = struct_lv_obj_class_t_570426833 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj_class.h:63:3
  lv_event_code_t_570426852 = enum_lv_event_code_t_570426851 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:92:3
  lv_event_t_570426854 = struct_lv_event_t_570426847 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:104:3
  lv_event_cb_t_570426856 = proc (a0: ptr lv_event_t_570426855): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:111:16
  struct_lv_hit_test_info_t_570426858 {.pure, inheritable, bycopy.} = object
    point*: ptr lv_point_t_570426471 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:120:9
    res*: bool
  lv_hit_test_info_t_570426860 = struct_lv_hit_test_info_t_570426859 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:123:3
  struct_lv_cover_check_info_t_570426862 {.pure, inheritable, bycopy.} = object
    res*: lv_cover_res_t_570426825 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:130:9
    area*: ptr lv_area_t_570426475
  lv_cover_check_info_t_570426864 = struct_lv_cover_check_info_t_570426863 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_event.h:133:3
  lv_key_t_570426866 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_group.h:43:17
  lv_group_focus_cb_t_570426868 = proc (a0: ptr struct_lv_group_t_570426785): void {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_group.h:52:16
  lv_group_edge_cb_t_570426870 = proc (a0: ptr struct_lv_group_t_570426785;
                                       a1: bool): void {.cdecl.} ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_group.h:53:16
  lv_group_t_570426872 = struct_lv_group_t_570426785 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_group.h:78:3
  lv_group_refocus_policy_t_570426876 = enum_lv_group_refocus_policy_t_570426875 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_group.h:84:3
  struct_lv_obj_spec_attr_t_570426878 {.pure, inheritable, bycopy.} = object
    children*: ptr ptr struct_lv_obj_t_570426639 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:155:9
    child_cnt*: uint32
    group_p*: ptr lv_group_t_570426873
    event_dsc*: ptr struct_lv_event_dsc_t
    scroll*: lv_point_t_570426471
    ext_click_pad*: lv_coord_t_570426467
    ext_draw_size*: lv_coord_t_570426467
    scrollbar_mode* {.bitsize: 2'i64.}: lv_scrollbar_mode_t_570426805
    scroll_snap_x* {.bitsize: 2'i64.}: lv_scroll_snap_t_570426807
    scroll_snap_y* {.bitsize: 2'i64.}: lv_scroll_snap_t_570426807
    scroll_dir* {.bitsize: 4'i64.}: lv_dir_t_570426479
    event_dsc_cnt* {.bitsize: 6'i64.}: uint8
    layer_type* {.bitsize: 2'i64.}: uint8
  internal_lv_obj_spec_attr_t_570426880 = struct_lv_obj_spec_attr_t_570426879 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:172:3
  lv_obj_t_570426882 = struct_lv_obj_t_570426639 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_obj.h:193:3
  lv_theme_apply_cb_t_570426884 = proc (a0: ptr struct_lv_theme_t_570426759;
                                        a1: ptr lv_obj_t_570426883): void {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_theme.h:29:16
  lv_theme_t_570426886 = struct_lv_theme_t_570426759 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_theme.h:42:3
  lv_scr_load_anim_t_570426890 = enum_lv_scr_load_anim_t_570426889 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_disp.h:45:3
  struct_lv_font_fmt_txt_glyph_dsc_t_570426892 {.pure, inheritable, bycopy.} = object
    bitmap_index* {.bitsize: 20'i64.}: uint32 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:30:9
    adv_w* {.bitsize: 12'i64.}: uint32
    box_w*: uint8
    box_h*: uint8
    ofs_x*: int8
    ofs_y*: int8
  lv_font_fmt_txt_glyph_dsc_t_570426894 = struct_lv_font_fmt_txt_glyph_dsc_t_570426893 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:46:3
  lv_font_fmt_txt_cmap_type_t_570426896 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:56:17
  struct_lv_font_fmt_txt_cmap_t_570426898 {.pure, inheritable, bycopy.} = object
    range_start*: uint32     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:63:9
    range_length*: uint16
    glyph_id_start*: uint16
    unicode_list*: ptr uint16
    glyph_id_ofs_list*: pointer
    list_length*: uint16
    type_field*: lv_font_fmt_txt_cmap_type_t_570426897
  lv_font_fmt_txt_cmap_t_570426900 = struct_lv_font_fmt_txt_cmap_t_570426899 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:113:3
  struct_lv_font_fmt_txt_kern_pair_t_570426902 {.pure, inheritable, bycopy.} = object
    glyph_ids*: pointer      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:116:9
    values*: cstring
    pair_cnt* {.bitsize: 30'i64.}: uint32
    glyph_ids_size* {.bitsize: 2'i64.}: uint32
  lv_font_fmt_txt_kern_pair_t_570426904 = struct_lv_font_fmt_txt_kern_pair_t_570426903 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:128:3
  struct_lv_font_fmt_txt_kern_classes_t_570426906 {.pure, inheritable, bycopy.} = object
    class_pair_values*: cstring ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:131:9
    left_class_mapping*: ptr uint8
    right_class_mapping*: ptr uint8
    left_class_cnt*: uint8
    right_class_cnt*: uint8
  lv_font_fmt_txt_kern_classes_t_570426908 = struct_lv_font_fmt_txt_kern_classes_t_570426907 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:145:3
  lv_font_fmt_txt_bitmap_format_t_570426912 = enum_lv_font_fmt_txt_bitmap_format_t_570426911 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:152:3
  struct_lv_font_fmt_txt_glyph_cache_t_570426914 {.pure, inheritable, bycopy.} = object
    last_letter*: uint32     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:154:9
    last_glyph_id*: uint32
  lv_font_fmt_txt_glyph_cache_t_570426916 = struct_lv_font_fmt_txt_glyph_cache_t_570426915 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:157:3
  struct_lv_font_fmt_txt_dsc_t_570426918 {.pure, inheritable, bycopy.} = object
    glyph_bitmap*: ptr uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:160:9
    glyph_dsc*: ptr lv_font_fmt_txt_glyph_dsc_t_570426895
    cmaps*: ptr lv_font_fmt_txt_cmap_t_570426901
    kern_dsc*: pointer
    kern_scale*: uint16
    cmap_num* {.bitsize: 9'i64.}: uint16
    bpp* {.bitsize: 4'i64.}: uint16
    kern_classes* {.bitsize: 1'i64.}: uint16
    bitmap_format* {.bitsize: 2'i64.}: uint16
    cache*: ptr lv_font_fmt_txt_glyph_cache_t_570426917
  lv_font_fmt_txt_dsc_t_570426920 = struct_lv_font_fmt_txt_dsc_t_570426919 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/font/lv_font_fmt_txt.h:198:3
  lv_arc_mode_t_570426922 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_arc.h:35:17
  struct_lv_arc_t_570426924 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_arc.h:37:9
    rotation*: uint16
    indic_angle_start*: uint16
    indic_angle_end*: uint16
    bg_angle_start*: uint16
    bg_angle_end*: uint16
    value*: int16
    min_value*: int16
    max_value*: int16
    dragging* {.bitsize: 1'i64.}: uint32
    type_field* {.bitsize: 2'i64.}: uint32
    min_close* {.bitsize: 1'i64.}: uint32
    in_out* {.bitsize: 1'i64.}: uint32
    chg_rate*: uint32
    last_tick*: uint32
    last_angle*: int16
  lv_arc_t_570426926 = struct_lv_arc_t_570426925 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_arc.h:54:3
  lv_arc_draw_part_type_t_570426930 = enum_lv_arc_draw_part_type_t_570426929 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_arc.h:66:3
  struct_lv_btn_t_570426932 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btn.h:29:9
  lv_btn_t_570426934 = struct_lv_btn_t_570426933 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btn.h:31:3
  struct_lv_img_t_570426936 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_img.h:40:9
    src*: pointer
    offset*: lv_point_t_570426471
    w*: lv_coord_t_570426467
    h*: lv_coord_t_570426467
    angle*: uint16
    pivot*: lv_point_t_570426471
    zoom*: uint16
    src_type* {.bitsize: 2'i64.}: uint8
    cf* {.bitsize: 5'i64.}: uint8
    antialias* {.bitsize: 1'i64.}: uint8
    obj_size_mode* {.bitsize: 2'i64.}: uint8
  lv_img_t_570426938 = struct_lv_img_t_570426937 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_img.h:53:3
  lv_img_size_mode_t_570426940 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_img.h:72:17
  lv_label_long_mode_t_570426942 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:51:17
  struct_lv_label_t_dot_t {.union, bycopy.} = object
    tmp_ptr*: cstring
    tmp*: array[4'i64, cschar]
  struct_lv_label_t_570426944 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:53:9
    text*: cstring
    dot*: struct_lv_label_t_dot_t
    dot_end*: uint32
    hint*: lv_draw_label_hint_t_570426663
    sel_start*: uint32
    sel_end*: uint32
    offset*: lv_point_t_570426471
    long_mode* {.bitsize: 3'i64.}: lv_label_long_mode_t_570426943
    static_txt* {.bitsize: 1'i64.}: uint8
    recolor* {.bitsize: 1'i64.}: uint8
    expand* {.bitsize: 1'i64.}: uint8
    dot_tmp_alloc* {.bitsize: 1'i64.}: uint8
  lv_label_t_570426946 = struct_lv_label_t_570426945 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:77:3
  struct_lv_line_t_570426948 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_line.h:31:9
    point_array*: ptr lv_point_t_570426471
    point_num*: uint16
    y_inv* {.bitsize: 1'i64.}: uint8
  lv_line_t_570426950 = struct_lv_line_t_570426949 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_line.h:36:3
  lv_table_cell_ctrl_t_570426952 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:47:18
  struct_lv_table_cell_t_570426954 {.pure, inheritable, bycopy.} = object
    ctrl*: lv_table_cell_ctrl_t_570426953 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:50:9
    user_data*: pointer
    txt*: ptr UncheckedArray[cschar]
  lv_table_cell_t_570426956 = struct_lv_table_cell_t_570426955 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:56:3
  struct_lv_table_t_570426958 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:59:9
    col_cnt*: uint16
    row_cnt*: uint16
    cell_data*: ptr ptr lv_table_cell_t_570426957
    row_h*: ptr lv_coord_t_570426467
    col_w*: ptr lv_coord_t_570426467
    col_act*: uint16
    row_act*: uint16
  lv_table_t_570426960 = struct_lv_table_t_570426959 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:68:3
  lv_table_draw_part_type_t_570426964 = enum_lv_table_draw_part_type_t_570426963 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:78:3
  struct_lv_checkbox_t_570426966 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_checkbox.h:29:9
    txt*: cstring
    static_txt* {.bitsize: 1'i64.}: uint32
  lv_checkbox_t_570426968 = struct_lv_checkbox_t_570426967 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_checkbox.h:33:3
  lv_checkbox_draw_part_type_t_570426972 = enum_lv_checkbox_draw_part_type_t_570426971 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_checkbox.h:43:3
  lv_bar_mode_t_570426974 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_bar.h:38:17
  struct_lv_bar_anim_t_570426976 {.pure, inheritable, bycopy.} = object
    bar*: ptr lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_bar.h:40:9
    anim_start*: int32
    anim_end*: int32
    anim_state*: int32
  internal_lv_bar_anim_t_570426978 = struct_lv_bar_anim_t_570426977 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_bar.h:45:3
  struct_lv_bar_t_570426980 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_bar.h:47:9
    cur_value*: int32
    min_value*: int32
    max_value*: int32
    start_value*: int32
    indic_area*: lv_area_t_570426475
    cur_value_anim*: internal_lv_bar_anim_t_570426979
    start_value_anim*: internal_lv_bar_anim_t_570426979
    mode* {.bitsize: 2'i64.}: lv_bar_mode_t_570426975
  lv_bar_t_570426982 = struct_lv_bar_t_570426981 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_bar.h:57:3
  lv_bar_draw_part_type_t_570426986 = enum_lv_bar_draw_part_type_t_570426985 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_bar.h:67:3
  lv_slider_mode_t_570426988 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_slider.h:41:17
  struct_lv_slider_t_570426990 {.pure, inheritable, bycopy.} = object
    bar*: lv_bar_t_570426983 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_slider.h:43:9
    left_knob_area*: lv_area_t_570426475
    right_knob_area*: lv_area_t_570426475
    value_to_set*: ptr int32
    dragging* {.bitsize: 1'i64.}: uint8
    left_knob_focus* {.bitsize: 1'i64.}: uint8
  lv_slider_t_570426992 = struct_lv_slider_t_570426991 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_slider.h:50:3
  lv_slider_draw_part_type_t_570426996 = enum_lv_slider_draw_part_type_t_570426995 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_slider.h:61:3
  lv_btnmatrix_ctrl_t_570426998 = uint16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:50:18
  lv_btnmatrix_btn_draw_cb_t_570427000 = proc (a0: ptr lv_obj_t_570426883;
      a1: uint32; a2: ptr lv_area_t_570426475; a3: ptr lv_area_t_570426475): bool {.
      cdecl.}                ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:52:16
  struct_lv_btnmatrix_t_570427002 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:56:9
    map_p*: ptr cstring
    button_areas*: ptr lv_area_t_570426475
    ctrl_bits*: ptr lv_btnmatrix_ctrl_t_570426999
    btn_cnt*: uint16
    row_cnt*: uint16
    btn_id_sel*: uint16
    one_check* {.bitsize: 1'i64.}: uint8
  lv_btnmatrix_t_570427004 = struct_lv_btnmatrix_t_570427003 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:65:3
  lv_btnmatrix_draw_part_type_t_570427008 = enum_lv_btnmatrix_draw_part_type_t_570427007 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:75:3
  struct_lv_dropdown_t_570427010 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_dropdown.h:38:9
    list*: ptr lv_obj_t_570426883
    text*: cstring
    symbol*: pointer
    options*: cstring
    option_cnt*: uint16
    sel_opt_id*: uint16
    sel_opt_id_orig*: uint16
    pr_opt_id*: uint16
    dir* {.bitsize: 4'i64.}: lv_dir_t_570426479
    static_txt* {.bitsize: 1'i64.}: uint8
    selected_highlight* {.bitsize: 1'i64.}: uint8
  lv_dropdown_t_570427012 = struct_lv_dropdown_t_570427011 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_dropdown.h:51:3
  struct_lv_dropdown_list_t_570427014 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_dropdown.h:53:9
    dropdown*: ptr lv_obj_t_570426883
  lv_dropdown_list_t_570427016 = struct_lv_dropdown_list_t_570427015 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_dropdown.h:56:3
  lv_roller_mode_t_570427018 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_roller.h:42:17
  struct_lv_roller_t_570427020 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_roller.h:44:9
    option_cnt*: uint16
    sel_opt_id*: uint16
    sel_opt_id_ori*: uint16
    mode* {.bitsize: 1'i64.}: lv_roller_mode_t_570427019
    moved* {.bitsize: 1'i64.}: uint32
  lv_roller_t_570427022 = struct_lv_roller_t_570427021 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_roller.h:51:3
  struct_lv_textarea_t_cursor_t {.pure, inheritable, bycopy.} = object
    valid_x*: lv_coord_t_570426467
    pos*: uint32
    area*: lv_area_t_570426475
    txt_byte_pos*: uint32
    show* {.bitsize: 1'i64.}: uint8
    click_pos* {.bitsize: 1'i64.}: uint8
  struct_lv_textarea_t_570427024 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_textarea.h:40:9
    label*: ptr lv_obj_t_570426883
    placeholder_txt*: cstring
    pwd_tmp*: cstring
    pwd_bullet*: cstring
    accepted_chars*: cstring
    max_length*: uint32
    pwd_show_time*: uint16
    cursor*: struct_lv_textarea_t_cursor_t
    sel_start*: uint32
    sel_end*: uint32
    text_sel_in_prog* {.bitsize: 1'i64.}: uint8
    text_sel_en* {.bitsize: 1'i64.}: uint8
    pwd_mode* {.bitsize: 1'i64.}: uint8
    one_line* {.bitsize: 1'i64.}: uint8
  lv_textarea_t_570427026 = struct_lv_textarea_t_570427025 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_textarea.h:67:3
  struct_lv_canvas_t_570427028 {.pure, inheritable, bycopy.} = object
    img*: lv_img_t_570426939 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_canvas.h:34:9
    dsc*: lv_img_dsc_t_570426589
  lv_canvas_t_570427030 = struct_lv_canvas_t_570427029 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_canvas.h:37:3
  struct_lv_switch_t_570427032 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_switch.h:33:9
    anim_state*: int32
  lv_switch_t_570427034 = struct_lv_switch_t_570427033 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_switch.h:36:3
  lv_flex_align_t_570427038 = enum_lv_flex_align_t_570427037 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/flex/lv_flex.h:44:3
  lv_flex_flow_t_570427042 = enum_lv_flex_flow_t_570427041 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/flex/lv_flex.h:55:3
  lv_grid_align_t_570427046 = enum_lv_grid_align_t_570427045 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/grid/lv_grid.h:50:3
  internal_keep_pedantic_happy_570427048 = cint ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/others/gridnav/lv_gridnav.h:20:13
  struct_lv_animimg_t_570427050 {.pure, inheritable, bycopy.} = object
    img*: lv_img_t_570426939 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/animimg/lv_animimg.h:36:9
    anim*: lv_anim_t_570426457
    dsc*: ptr pointer
    pic_count*: int8
  lv_animimg_t_570427052 = struct_lv_animimg_t_570427051 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/animimg/lv_animimg.h:42:3
  lv_animimg_part_t_570427054 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/animimg/lv_animimg.h:49:17
  struct_lv_calendar_date_t_570427056 {.pure, inheritable, bycopy.} = object
    year*: uint16            ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/calendar/lv_calendar.h:31:9
    month*: int8
    day*: int8
  lv_calendar_date_t_570427058 = struct_lv_calendar_date_t_570427057 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/calendar/lv_calendar.h:35:3
  struct_lv_calendar_t_570427060 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/calendar/lv_calendar.h:38:9
    btnm*: ptr lv_obj_t_570426883
    today*: lv_calendar_date_t_570427059
    showed_date*: lv_calendar_date_t_570427059
    highlighted_dates*: ptr lv_calendar_date_t_570427059
    highlighted_dates_num*: uint16
    map*: array[56'i64, cstring]
    nums*: array[42'i64, array[4'i64, cschar]]
  lv_calendar_t_570427062 = struct_lv_calendar_t_570427061 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/calendar/lv_calendar.h:49:3
  lv_chart_type_t_570427064 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:45:17
  lv_chart_update_mode_t_570427066 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:54:17
  lv_chart_axis_t_570427068 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:66:17
  struct_lv_chart_series_t_570427070 {.pure, inheritable, bycopy.} = object
    x_points*: ptr lv_coord_t_570426467 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:71:9
    y_points*: ptr lv_coord_t_570426467
    color*: lv_color_t_570426405
    start_point*: uint16
    hidden* {.bitsize: 1'i64.}: uint8
    x_ext_buf_assigned* {.bitsize: 1'i64.}: uint8
    y_ext_buf_assigned* {.bitsize: 1'i64.}: uint8
    x_axis_sec* {.bitsize: 1'i64.}: uint8
    y_axis_sec* {.bitsize: 1'i64.}: uint8
  lv_chart_series_t_570427072 = struct_lv_chart_series_t_570427071 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:81:3
  struct_lv_chart_cursor_t_570427074 {.pure, inheritable, bycopy.} = object
    pos*: lv_point_t_570426471 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:83:9
    point_id*: lv_coord_t_570426467
    color*: lv_color_t_570426405
    ser*: ptr lv_chart_series_t_570427073
    dir*: lv_dir_t_570426479
    pos_set* {.bitsize: 1'i64.}: uint8
  lv_chart_cursor_t_570427076 = struct_lv_chart_cursor_t_570427075 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:90:3
  struct_lv_chart_tick_dsc_t_570427078 {.pure, inheritable, bycopy.} = object
    major_len*: lv_coord_t_570426467 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:92:9
    minor_len*: lv_coord_t_570426467
    draw_size*: lv_coord_t_570426467
    minor_cnt* {.bitsize: 15'i64.}: uint32
    major_cnt* {.bitsize: 15'i64.}: uint32
    label_en* {.bitsize: 1'i64.}: uint32
  lv_chart_tick_dsc_t_570427080 = struct_lv_chart_tick_dsc_t_570427079 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:99:3
  struct_lv_chart_t_570427082 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:102:9
    series_ll*: lv_ll_t_570426743
    cursor_ll*: lv_ll_t_570426743
    tick*: array[4'i64, lv_chart_tick_dsc_t_570427081]
    ymin*: array[2'i64, lv_coord_t_570426467]
    ymax*: array[2'i64, lv_coord_t_570426467]
    xmin*: array[2'i64, lv_coord_t_570426467]
    xmax*: array[2'i64, lv_coord_t_570426467]
    pressed_point_id*: lv_coord_t_570426467
    hdiv_cnt*: uint16
    vdiv_cnt*: uint16
    point_cnt*: uint16
    zoom_x*: uint16
    zoom_y*: uint16
    type_field* {.bitsize: 3'i64.}: lv_chart_type_t_570427065
    update_mode* {.bitsize: 1'i64.}: lv_chart_update_mode_t_570427067
  lv_chart_t_570427084 = struct_lv_chart_t_570427083 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:119:3
  lv_chart_draw_part_type_t_570427088 = enum_lv_chart_draw_part_type_t_570427087 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/chart/lv_chart.h:135:3
  lv_keyboard_mode_t_570427090 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/keyboard/lv_keyboard.h:49:17
  struct_lv_keyboard_t_570427092 {.pure, inheritable, bycopy.} = object
    btnm*: lv_btnmatrix_t_570427005 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/keyboard/lv_keyboard.h:52:9
    ta*: ptr lv_obj_t_570426883
    mode*: lv_keyboard_mode_t_570427091
    popovers* {.bitsize: 1'i64.}: uint8
  lv_keyboard_t_570427094 = struct_lv_keyboard_t_570427093 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/keyboard/lv_keyboard.h:57:3
  lv_menu_mode_header_t_570427096 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:33:17
  lv_menu_mode_root_back_btn_t_570427098 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:39:17
  struct_lv_menu_load_page_event_data_t_570427100 {.pure, inheritable, bycopy.} = object
    menu*: ptr lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:41:16
    page*: ptr lv_obj_t_570426883
  lv_menu_load_page_event_data_t_570427102 = struct_lv_menu_load_page_event_data_t_570427101 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:44:3
  struct_lv_menu_history_t_570427104 {.pure, inheritable, bycopy.} = object
    page*: ptr lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:46:9
  lv_menu_history_t_570427106 = struct_lv_menu_history_t_570427105 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:48:3
  struct_lv_menu_t_570427108 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:50:9
    storage*: ptr lv_obj_t_570426883
    main*: ptr lv_obj_t_570426883
    main_page*: ptr lv_obj_t_570426883
    main_header*: ptr lv_obj_t_570426883
    main_header_back_btn*: ptr lv_obj_t_570426883
    main_header_title*: ptr lv_obj_t_570426883
    sidebar*: ptr lv_obj_t_570426883
    sidebar_page*: ptr lv_obj_t_570426883
    sidebar_header*: ptr lv_obj_t_570426883
    sidebar_header_back_btn*: ptr lv_obj_t_570426883
    sidebar_header_title*: ptr lv_obj_t_570426883
    selected_tab*: ptr lv_obj_t_570426883
    history_ll*: lv_ll_t_570426743
    cur_depth*: uint8
    prev_depth*: uint8
    sidebar_generated* {.bitsize: 1'i64.}: uint8
    mode_header* {.bitsize: 2'i64.}: lv_menu_mode_header_t_570427097
    mode_root_back_btn* {.bitsize: 1'i64.}: lv_menu_mode_root_back_btn_t_570427099
  lv_menu_t_570427110 = struct_lv_menu_t_570427109 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:72:3
  struct_lv_menu_page_t_570427112 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:74:9
    title*: cstring
  lv_menu_page_t_570427114 = struct_lv_menu_page_t_570427113 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/menu/lv_menu.h:77:3
  struct_lv_msgbox_t_570427116 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/msgbox/lv_msgbox.h:37:9
    title*: ptr lv_obj_t_570426883
    close_btn*: ptr lv_obj_t_570426883
    content*: ptr lv_obj_t_570426883
    text*: ptr lv_obj_t_570426883
    btns*: ptr lv_obj_t_570426883
  lv_msgbox_t_570427118 = struct_lv_msgbox_t_570427117 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/msgbox/lv_msgbox.h:44:3
  struct_lv_meter_scale_t_570427120 {.pure, inheritable, bycopy.} = object
    tick_color*: lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:33:9
    tick_cnt*: uint16
    tick_length*: uint16
    tick_width*: uint16
    tick_major_color*: lv_color_t_570426405
    tick_major_nth*: uint16
    tick_major_length*: uint16
    tick_major_width*: uint16
    label_gap*: int16
    min*: int32
    max*: int32
    r_mod*: int16
    angle_range*: uint16
    rotation*: int16
  lv_meter_scale_t_570427122 = struct_lv_meter_scale_t_570427121 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:51:3
  lv_meter_indicator_type_t_570427124 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:59:17
  struct_lv_meter_indicator_t_type_data_t_needle_img_t {.pure, inheritable,
      bycopy.} = object
    src*: pointer
    pivot*: lv_point_t_570426471
  struct_lv_meter_indicator_t_type_data_t_needle_line_t {.pure, inheritable,
      bycopy.} = object
    width*: uint16
    r_mod*: int16
    color*: lv_color_t_570426405
  struct_lv_meter_indicator_t_type_data_t_arc_t {.pure, inheritable, bycopy.} = object
    width*: uint16
    src*: pointer
    color*: lv_color_t_570426405
    r_mod*: int16
  struct_lv_meter_indicator_t_type_data_t_scale_lines_t {.pure, inheritable,
      bycopy.} = object
    width_mod*: int16
    color_start*: lv_color_t_570426405
    color_end*: lv_color_t_570426405
    local_grad* {.bitsize: 1'i64.}: uint8
  struct_lv_meter_indicator_t_type_data_t {.union, bycopy.} = object
    needle_img*: struct_lv_meter_indicator_t_type_data_t_needle_img_t
    needle_line*: struct_lv_meter_indicator_t_type_data_t_needle_line_t
    arc*: struct_lv_meter_indicator_t_type_data_t_arc_t
    scale_lines*: struct_lv_meter_indicator_t_type_data_t_scale_lines_t
  struct_lv_meter_indicator_t_570427126 {.pure, inheritable, bycopy.} = object
    scale*: ptr lv_meter_scale_t_570427123 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:61:9
    type_field*: lv_meter_indicator_type_t_570427125
    opa*: lv_opa_t_570426521
    start_value*: int32
    end_value*: int32
    type_data*: struct_lv_meter_indicator_t_type_data_t
  lv_meter_indicator_t_570427128 = struct_lv_meter_indicator_t_570427127 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:90:3
  struct_lv_meter_t_570427130 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:93:9
    scale_ll*: lv_ll_t_570426743
    indicator_ll*: lv_ll_t_570426743
  lv_meter_t_570427132 = struct_lv_meter_t_570427131 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:97:3
  lv_meter_draw_part_type_t_570427136 = enum_lv_meter_draw_part_type_t_570427135 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/meter/lv_meter.h:110:3
  struct_lv_spinbox_t_570427138 {.pure, inheritable, bycopy.} = object
    ta*: lv_textarea_t_570427027 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/spinbox/lv_spinbox.h:35:9
    value*: int32
    range_max*: int32
    range_min*: int32
    step*: int32
    digit_count* {.bitsize: 4'i64.}: uint16
    dec_point_pos* {.bitsize: 4'i64.}: uint16
    rollover* {.bitsize: 1'i64.}: uint16
    digit_step_dir* {.bitsize: 2'i64.}: uint16
  lv_spinbox_t_570427140 = struct_lv_spinbox_t_570427139 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/spinbox/lv_spinbox.h:46:3
  struct_lv_tabview_t_570427142 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/tabview/lv_tabview.h:28:9
    map*: ptr cstring
    tab_cnt*: uint16
    tab_cur*: uint16
    tab_pos*: lv_dir_t_570426479
  lv_tabview_t_570427144 = struct_lv_tabview_t_570427143 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/tabview/lv_tabview.h:34:3
  struct_lv_tileview_t_570427146 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/tileview/lv_tileview.h:27:9
    tile_act*: ptr lv_obj_t_570426883
  lv_tileview_t_570427148 = struct_lv_tileview_t_570427147 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/tileview/lv_tileview.h:30:3
  struct_lv_tileview_tile_t_570427150 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/tileview/lv_tileview.h:32:9
    dir*: lv_dir_t_570426479
  lv_tileview_tile_t_570427152 = struct_lv_tileview_tile_t_570427151 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/tileview/lv_tileview.h:35:3
  struct_lv_win_t_570427154 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/win/lv_win.h:25:9
  lv_win_t_570427156 = struct_lv_win_t_570427155 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/win/lv_win.h:27:3
  lv_colorwheel_mode_t_570427158 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/colorwheel/lv_colorwheel.h:33:17
  struct_lv_colorwheel_t_knob_t {.pure, inheritable, bycopy.} = object
    pos*: lv_point_t_570426471
    recolor* {.bitsize: 1'i64.}: uint8
  struct_lv_colorwheel_t_570427160 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/colorwheel/lv_colorwheel.h:37:9
    hsv*: lv_color_hsv_t_570426519
    knob*: struct_lv_colorwheel_t_knob_t
    last_click_time*: uint32
    last_change_time*: uint32
    last_press_point*: lv_point_t_570426471
    mode* {.bitsize: 2'i64.}: lv_colorwheel_mode_t_570427159
    mode_fixed* {.bitsize: 1'i64.}: uint8
  lv_colorwheel_t_570427162 = struct_lv_colorwheel_t_570427161 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/colorwheel/lv_colorwheel.h:49:3
  struct_lv_led_t_570427164 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:39:9
    color*: lv_color_t_570426405
    bright*: uint8
  lv_led_t_570427166 = struct_lv_led_t_570427165 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:43:3
  lv_led_draw_part_type_t_570427170 = enum_lv_led_draw_part_type_t_570427169 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:53:3
  lv_imgbtn_state_t_570427174 = enum_lv_imgbtn_state_t_570427173 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/imgbtn/lv_imgbtn.h:31:3
  struct_lv_imgbtn_t_570427176 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/imgbtn/lv_imgbtn.h:37:9
    img_src_mid*: array[6'i64, pointer]
    img_src_left*: array[6'i64, pointer]
    img_src_right*: array[6'i64, pointer]
    act_cf*: lv_img_cf_t_570426581
  lv_imgbtn_t_570427178 = struct_lv_imgbtn_t_570427177 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/imgbtn/lv_imgbtn.h:43:3
  lv_span_overflow_t_570427180 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/span/lv_span.h:34:17
  lv_span_mode_t_570427182 = uint8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/span/lv_span.h:41:17
  struct_lv_span_t_570427184 {.pure, inheritable, bycopy.} = object
    txt*: cstring            ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/span/lv_span.h:43:9
    spangroup*: ptr lv_obj_t_570426883
    style*: lv_style_t_570426579
    static_flag* {.bitsize: 1'i64.}: uint8
  lv_span_t_570427186 = struct_lv_span_t_570427185 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/span/lv_span.h:48:3
  struct_lv_spangroup_t_570427188 {.pure, inheritable, bycopy.} = object
    obj*: lv_obj_t_570426883 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/span/lv_span.h:51:9
    lines*: int32
    indent*: lv_coord_t_570426467
    cache_w*: lv_coord_t_570426467
    cache_h*: lv_coord_t_570426467
    child_ll*: lv_ll_t_570426743
    mode* {.bitsize: 2'i64.}: uint8
    overflow* {.bitsize: 1'i64.}: uint8
    refresh* {.bitsize: 1'i64.}: uint8
  lv_spangroup_t_570427190 = struct_lv_spangroup_t_570427189 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/span/lv_span.h:61:3
  struct_lv_span_t_570427185 = (when declared(struct_lv_span_t):
    when ownSizeof(struct_lv_span_t) != ownSizeof(struct_lv_span_t_570427184):
      static :
        warning("Declaration of " & "struct_lv_span_t" &
            " exists but with different size")
    struct_lv_span_t
  else:
    struct_lv_span_t_570427184)
  struct_lv_chart_t_570427083 = (when declared(struct_lv_chart_t):
    when ownSizeof(struct_lv_chart_t) != ownSizeof(struct_lv_chart_t_570427082):
      static :
        warning("Declaration of " & "struct_lv_chart_t" &
            " exists but with different size")
    struct_lv_chart_t
  else:
    struct_lv_chart_t_570427082)
  enum_lv_cover_res_t_570426823 = (when declared(enum_lv_cover_res_t):
    when ownSizeof(enum_lv_cover_res_t) != ownSizeof(enum_lv_cover_res_t_570426822):
      static :
        warning("Declaration of " & "enum_lv_cover_res_t" &
            " exists but with different size")
    enum_lv_cover_res_t
  else:
    enum_lv_cover_res_t_570426822)
  lv_obj_draw_part_type_t_570426797 = (when declared(lv_obj_draw_part_type_t):
    when ownSizeof(lv_obj_draw_part_type_t) !=
        ownSizeof(lv_obj_draw_part_type_t_570426796):
      static :
        warning("Declaration of " & "lv_obj_draw_part_type_t" &
            " exists but with different size")
    lv_obj_draw_part_type_t
  else:
    lv_obj_draw_part_type_t_570426796)
  struct_lv_event_t_570426847 = (when declared(struct_lv_event_t):
    when ownSizeof(struct_lv_event_t) != ownSizeof(struct_lv_event_t_570426846):
      static :
        warning("Declaration of " & "struct_lv_event_t" &
            " exists but with different size")
    struct_lv_event_t
  else:
    struct_lv_event_t_570426846)
  lv_style_prop_t_570426565 = (when declared(lv_style_prop_t):
    when ownSizeof(lv_style_prop_t) != ownSizeof(lv_style_prop_t_570426564):
      static :
        warning("Declaration of " & "lv_style_prop_t" &
            " exists but with different size")
    lv_style_prop_t
  else:
    lv_style_prop_t_570426564)
  internal_lv_obj_style_transition_dsc_t_570426821 = (when declared(
      internal_lv_obj_style_transition_dsc_t):
    when ownSizeof(internal_lv_obj_style_transition_dsc_t) !=
        ownSizeof(internal_lv_obj_style_transition_dsc_t_570426820):
      static :
        warning("Declaration of " & "internal_lv_obj_style_transition_dsc_t" &
            " exists but with different size")
    internal_lv_obj_style_transition_dsc_t
  else:
    internal_lv_obj_style_transition_dsc_t_570426820)
  lv_grad_dsc_t_570426557 = (when declared(lv_grad_dsc_t):
    when ownSizeof(lv_grad_dsc_t) != ownSizeof(lv_grad_dsc_t_570426556):
      static :
        warning("Declaration of " & "lv_grad_dsc_t" &
            " exists but with different size")
    lv_grad_dsc_t
  else:
    lv_grad_dsc_t_570426556)
  lv_anim_exec_xcb_t_570426445 = (when declared(lv_anim_exec_xcb_t):
    when ownSizeof(lv_anim_exec_xcb_t) != ownSizeof(lv_anim_exec_xcb_t_570426444):
      static :
        warning("Declaration of " & "lv_anim_exec_xcb_t" &
            " exists but with different size")
    lv_anim_exec_xcb_t
  else:
    lv_anim_exec_xcb_t_570426444)
  lv_color_t_570426405 = (when declared(lv_color_t):
    when ownSizeof(lv_color_t) != ownSizeof(lv_color_t_570426401):
      static :
        warning("Declaration of " & "lv_color_t" &
            " exists but with different size")
    lv_color_t
  else:
    lv_color_t_570426401)
  lv_draw_mask_line_side_t_570426689 = (when declared(lv_draw_mask_line_side_t):
    when ownSizeof(lv_draw_mask_line_side_t) !=
        ownSizeof(lv_draw_mask_line_side_t_570426688):
      static :
        warning("Declaration of " & "lv_draw_mask_line_side_t" &
            " exists but with different size")
    lv_draw_mask_line_side_t
  else:
    lv_draw_mask_line_side_t_570426688)
  struct_lv_draw_mask_saved_t_570426679 = (when declared(
      struct_lv_draw_mask_saved_t):
    when ownSizeof(struct_lv_draw_mask_saved_t) !=
        ownSizeof(struct_lv_draw_mask_saved_t_570426678):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_saved_t" &
            " exists but with different size")
    struct_lv_draw_mask_saved_t
  else:
    struct_lv_draw_mask_saved_t_570426678)
  lv_btn_t_570426935 = (when declared(lv_btn_t):
    when ownSizeof(lv_btn_t) != ownSizeof(lv_btn_t_570426934):
      static :
        warning("Declaration of " & "lv_btn_t" &
            " exists but with different size")
    lv_btn_t
  else:
    lv_btn_t_570426934)
  struct_lv_cover_check_info_t_570426863 = (when declared(
      struct_lv_cover_check_info_t):
    when ownSizeof(struct_lv_cover_check_info_t) !=
        ownSizeof(struct_lv_cover_check_info_t_570426862):
      static :
        warning("Declaration of " & "struct_lv_cover_check_info_t" &
            " exists but with different size")
    struct_lv_cover_check_info_t
  else:
    struct_lv_cover_check_info_t_570426862)
  lv_bar_draw_part_type_t_570426987 = (when declared(lv_bar_draw_part_type_t):
    when ownSizeof(lv_bar_draw_part_type_t) !=
        ownSizeof(lv_bar_draw_part_type_t_570426986):
      static :
        warning("Declaration of " & "lv_bar_draw_part_type_t" &
            " exists but with different size")
    lv_bar_draw_part_type_t
  else:
    lv_bar_draw_part_type_t_570426986)
  lv_ll_t_570426743 = (when declared(lv_ll_t):
    when ownSizeof(lv_ll_t) != ownSizeof(lv_ll_t_570426742):
      static :
        warning("Declaration of " & "lv_ll_t" &
            " exists but with different size")
    lv_ll_t
  else:
    lv_ll_t_570426742)
  struct_lv_draw_mask_fade_param_t_570426713 = (when declared(
      struct_lv_draw_mask_fade_param_t):
    when ownSizeof(struct_lv_draw_mask_fade_param_t) !=
        ownSizeof(struct_lv_draw_mask_fade_param_t_570426712):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_fade_param_t" &
            " exists but with different size")
    struct_lv_draw_mask_fade_param_t
  else:
    struct_lv_draw_mask_fade_param_t_570426712)
  struct_lv_fs_file_t_570426607 = (when declared(struct_lv_fs_file_t):
    when ownSizeof(struct_lv_fs_file_t) != ownSizeof(struct_lv_fs_file_t_570426606):
      static :
        warning("Declaration of " & "struct_lv_fs_file_t" &
            " exists but with different size")
    struct_lv_fs_file_t
  else:
    struct_lv_fs_file_t_570426606)
  struct_lv_disp_t_570426757 = (when declared(struct_lv_disp_t):
    when ownSizeof(struct_lv_disp_t) != ownSizeof(struct_lv_disp_t_570426756):
      static :
        warning("Declaration of " & "struct_lv_disp_t" &
            " exists but with different size")
    struct_lv_disp_t
  else:
    struct_lv_disp_t_570426756)
  lv_tileview_tile_t_570427153 = (when declared(lv_tileview_tile_t):
    when ownSizeof(lv_tileview_tile_t) != ownSizeof(lv_tileview_tile_t_570427152):
      static :
        warning("Declaration of " & "lv_tileview_tile_t" &
            " exists but with different size")
    lv_tileview_tile_t
  else:
    lv_tileview_tile_t_570427152)
  enum_lv_flex_align_t_570427037 = (when declared(enum_lv_flex_align_t):
    when ownSizeof(enum_lv_flex_align_t) != ownSizeof(enum_lv_flex_align_t_570427036):
      static :
        warning("Declaration of " & "enum_lv_flex_align_t" &
            " exists but with different size")
    enum_lv_flex_align_t
  else:
    enum_lv_flex_align_t_570427036)
  lv_grid_align_t_570427047 = (when declared(lv_grid_align_t):
    when ownSizeof(lv_grid_align_t) != ownSizeof(lv_grid_align_t_570427046):
      static :
        warning("Declaration of " & "lv_grid_align_t" &
            " exists but with different size")
    lv_grid_align_t
  else:
    lv_grid_align_t_570427046)
  lv_fs_mode_t_570426593 = (when declared(lv_fs_mode_t):
    when ownSizeof(lv_fs_mode_t) != ownSizeof(lv_fs_mode_t_570426592):
      static :
        warning("Declaration of " & "lv_fs_mode_t" &
            " exists but with different size")
    lv_fs_mode_t
  else:
    lv_fs_mode_t_570426592)
  struct_lv_textarea_t_570427025 = (when declared(struct_lv_textarea_t):
    when ownSizeof(struct_lv_textarea_t) != ownSizeof(struct_lv_textarea_t_570427024):
      static :
        warning("Declaration of " & "struct_lv_textarea_t" &
            " exists but with different size")
    struct_lv_textarea_t
  else:
    struct_lv_textarea_t_570427024)
  lv_text_align_t_570426537 = (when declared(lv_text_align_t):
    when ownSizeof(lv_text_align_t) != ownSizeof(lv_text_align_t_570426536):
      static :
        warning("Declaration of " & "lv_text_align_t" &
            " exists but with different size")
    lv_text_align_t
  else:
    lv_text_align_t_570426536)
  lv_border_side_t_570426545 = (when declared(lv_border_side_t):
    when ownSizeof(lv_border_side_t) != ownSizeof(lv_border_side_t_570426544):
      static :
        warning("Declaration of " & "lv_border_side_t" &
            " exists but with different size")
    lv_border_side_t
  else:
    lv_border_side_t_570426544)
  internal_lv_indev_proc_t_570426781 = (when declared(internal_lv_indev_proc_t):
    when ownSizeof(internal_lv_indev_proc_t) !=
        ownSizeof(internal_lv_indev_proc_t_570426780):
      static :
        warning("Declaration of " & "internal_lv_indev_proc_t" &
            " exists but with different size")
    internal_lv_indev_proc_t
  else:
    internal_lv_indev_proc_t_570426780)
  lv_color8_t_570426505 = (when declared(lv_color8_t):
    when ownSizeof(lv_color8_t) != ownSizeof(lv_color8_t_570426504):
      static :
        warning("Declaration of " & "lv_color8_t" &
            " exists but with different size")
    lv_color8_t
  else:
    lv_color8_t_570426504)
  lv_anim_ready_cb_t_570426449 = (when declared(lv_anim_ready_cb_t):
    when ownSizeof(lv_anim_ready_cb_t) != ownSizeof(lv_anim_ready_cb_t_570426448):
      static :
        warning("Declaration of " & "lv_anim_ready_cb_t" &
            " exists but with different size")
    lv_anim_ready_cb_t
  else:
    lv_anim_ready_cb_t_570426448)
  struct_lv_disp_draw_buf_t_570426745 = (when declared(struct_lv_disp_draw_buf_t):
    when ownSizeof(struct_lv_disp_draw_buf_t) !=
        ownSizeof(struct_lv_disp_draw_buf_t_570426744):
      static :
        warning("Declaration of " & "struct_lv_disp_draw_buf_t" &
            " exists but with different size")
    struct_lv_disp_draw_buf_t
  else:
    struct_lv_disp_draw_buf_t_570426744)
  enum_lv_layer_type_t_570426827 = (when declared(enum_lv_layer_type_t):
    when ownSizeof(enum_lv_layer_type_t) != ownSizeof(enum_lv_layer_type_t_570426826):
      static :
        warning("Declaration of " & "enum_lv_layer_type_t" &
            " exists but with different size")
    enum_lv_layer_type_t
  else:
    enum_lv_layer_type_t_570426826)
  lv_meter_indicator_t_570427129 = (when declared(lv_meter_indicator_t):
    when ownSizeof(lv_meter_indicator_t) != ownSizeof(lv_meter_indicator_t_570427128):
      static :
        warning("Declaration of " & "lv_meter_indicator_t" &
            " exists but with different size")
    lv_meter_indicator_t
  else:
    lv_meter_indicator_t_570427128)
  lv_log_level_t_570426413 = (when declared(lv_log_level_t):
    when ownSizeof(lv_log_level_t) != ownSizeof(lv_log_level_t_570426412):
      static :
        warning("Declaration of " & "lv_log_level_t" &
            " exists but with different size")
    lv_log_level_t
  else:
    lv_log_level_t_570426412)
  enum_lv_bar_draw_part_type_t_570426985 = (when declared(
      enum_lv_bar_draw_part_type_t):
    when ownSizeof(enum_lv_bar_draw_part_type_t) !=
        ownSizeof(enum_lv_bar_draw_part_type_t_570426984):
      static :
        warning("Declaration of " & "enum_lv_bar_draw_part_type_t" &
            " exists but with different size")
    enum_lv_bar_draw_part_type_t
  else:
    enum_lv_bar_draw_part_type_t_570426984)
  internal_lv_img_cache_entry_t_570426635 = (when declared(
      internal_lv_img_cache_entry_t):
    when ownSizeof(internal_lv_img_cache_entry_t) !=
        ownSizeof(internal_lv_img_cache_entry_t_570426634):
      static :
        warning("Declaration of " & "internal_lv_img_cache_entry_t" &
            " exists but with different size")
    internal_lv_img_cache_entry_t
  else:
    internal_lv_img_cache_entry_t_570426634)
  lv_coord_t_570426467 = (when declared(lv_coord_t):
    when ownSizeof(lv_coord_t) != ownSizeof(lv_coord_t_570426466):
      static :
        warning("Declaration of " & "lv_coord_t" &
            " exists but with different size")
    lv_coord_t
  else:
    lv_coord_t_570426466)
  struct_lv_draw_mask_common_dsc_t_570426691 = (when declared(
      struct_lv_draw_mask_common_dsc_t):
    when ownSizeof(struct_lv_draw_mask_common_dsc_t) !=
        ownSizeof(struct_lv_draw_mask_common_dsc_t_570426690):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_common_dsc_t" &
            " exists but with different size")
    struct_lv_draw_mask_common_dsc_t
  else:
    struct_lv_draw_mask_common_dsc_t_570426690)
  lv_obj_tree_walk_res_t_570426801 = (when declared(lv_obj_tree_walk_res_t):
    when ownSizeof(lv_obj_tree_walk_res_t) != ownSizeof(lv_obj_tree_walk_res_t_570426800):
      static :
        warning("Declaration of " & "lv_obj_tree_walk_res_t" &
            " exists but with different size")
    lv_obj_tree_walk_res_t
  else:
    lv_obj_tree_walk_res_t_570426800)
  struct_lv_colorwheel_t_570427161 = (when declared(struct_lv_colorwheel_t):
    when ownSizeof(struct_lv_colorwheel_t) != ownSizeof(struct_lv_colorwheel_t_570427160):
      static :
        warning("Declaration of " & "struct_lv_colorwheel_t" &
            " exists but with different size")
    struct_lv_colorwheel_t
  else:
    struct_lv_colorwheel_t_570427160)
  struct_lv_tileview_t_570427147 = (when declared(struct_lv_tileview_t):
    when ownSizeof(struct_lv_tileview_t) != ownSizeof(struct_lv_tileview_t_570427146):
      static :
        warning("Declaration of " & "struct_lv_tileview_t" &
            " exists but with different size")
    struct_lv_tileview_t
  else:
    struct_lv_tileview_t_570427146)
  union_lv_color8_t_570426503 = (when declared(union_lv_color8_t):
    when ownSizeof(union_lv_color8_t) != ownSizeof(union_lv_color8_t_570426502):
      static :
        warning("Declaration of " & "union_lv_color8_t" &
            " exists but with different size")
    union_lv_color8_t
  else:
    union_lv_color8_t_570426502)
  enum_lv_event_code_t_570426851 = (when declared(enum_lv_event_code_t):
    when ownSizeof(enum_lv_event_code_t) != ownSizeof(enum_lv_event_code_t_570426850):
      static :
        warning("Declaration of " & "enum_lv_event_code_t" &
            " exists but with different size")
    enum_lv_event_code_t
  else:
    enum_lv_event_code_t_570426850)
  lv_indev_drv_t_570426777 = (when declared(lv_indev_drv_t):
    when ownSizeof(lv_indev_drv_t) != ownSizeof(lv_indev_drv_t_570426776):
      static :
        warning("Declaration of " & "lv_indev_drv_t" &
            " exists but with different size")
    lv_indev_drv_t
  else:
    lv_indev_drv_t_570426776)
  lv_img_decoder_dsc_t_570426631 = (when declared(lv_img_decoder_dsc_t):
    when ownSizeof(lv_img_decoder_dsc_t) != ownSizeof(lv_img_decoder_dsc_t_570426630):
      static :
        warning("Declaration of " & "lv_img_decoder_dsc_t" &
            " exists but with different size")
    lv_img_decoder_dsc_t
  else:
    lv_img_decoder_dsc_t_570426630)
  lv_menu_mode_root_back_btn_t_570427099 = (when declared(
      lv_menu_mode_root_back_btn_t):
    when ownSizeof(lv_menu_mode_root_back_btn_t) !=
        ownSizeof(lv_menu_mode_root_back_btn_t_570427098):
      static :
        warning("Declaration of " & "lv_menu_mode_root_back_btn_t" &
            " exists but with different size")
    lv_menu_mode_root_back_btn_t
  else:
    lv_menu_mode_root_back_btn_t_570427098)
  lv_keyboard_mode_t_570427091 = (when declared(lv_keyboard_mode_t):
    when ownSizeof(lv_keyboard_mode_t) != ownSizeof(lv_keyboard_mode_t_570427090):
      static :
        warning("Declaration of " & "lv_keyboard_mode_t" &
            " exists but with different size")
    lv_keyboard_mode_t
  else:
    lv_keyboard_mode_t_570427090)
  lv_font_fmt_txt_glyph_cache_t_570426917 = (when declared(
      lv_font_fmt_txt_glyph_cache_t):
    when ownSizeof(lv_font_fmt_txt_glyph_cache_t) !=
        ownSizeof(lv_font_fmt_txt_glyph_cache_t_570426916):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_glyph_cache_t" &
            " exists but with different size")
    lv_font_fmt_txt_glyph_cache_t
  else:
    lv_font_fmt_txt_glyph_cache_t_570426916)
  lv_img_decoder_close_f_t_570426627 = (when declared(lv_img_decoder_close_f_t):
    when ownSizeof(lv_img_decoder_close_f_t) !=
        ownSizeof(lv_img_decoder_close_f_t_570426626):
      static :
        warning("Declaration of " & "lv_img_decoder_close_f_t" &
            " exists but with different size")
    lv_img_decoder_close_f_t
  else:
    lv_img_decoder_close_f_t_570426626)
  lv_arc_t_570426927 = (when declared(lv_arc_t):
    when ownSizeof(lv_arc_t) != ownSizeof(lv_arc_t_570426926):
      static :
        warning("Declaration of " & "lv_arc_t" &
            " exists but with different size")
    lv_arc_t
  else:
    lv_arc_t_570426926)
  lv_chart_type_t_570427065 = (when declared(lv_chart_type_t):
    when ownSizeof(lv_chart_type_t) != ownSizeof(lv_chart_type_t_570427064):
      static :
        warning("Declaration of " & "lv_chart_type_t" &
            " exists but with different size")
    lv_chart_type_t
  else:
    lv_chart_type_t_570427064)
  lv_table_draw_part_type_t_570426965 = (when declared(lv_table_draw_part_type_t):
    when ownSizeof(lv_table_draw_part_type_t) !=
        ownSizeof(lv_table_draw_part_type_t_570426964):
      static :
        warning("Declaration of " & "lv_table_draw_part_type_t" &
            " exists but with different size")
    lv_table_draw_part_type_t
  else:
    lv_table_draw_part_type_t_570426964)
  enum_lv_fs_whence_t_570426595 = (when declared(enum_lv_fs_whence_t):
    when ownSizeof(enum_lv_fs_whence_t) != ownSizeof(enum_lv_fs_whence_t_570426594):
      static :
        warning("Declaration of " & "enum_lv_fs_whence_t" &
            " exists but with different size")
    enum_lv_fs_whence_t
  else:
    enum_lv_fs_whence_t_570426594)
  lv_fs_dir_t_570426613 = (when declared(lv_fs_dir_t):
    when ownSizeof(lv_fs_dir_t) != ownSizeof(lv_fs_dir_t_570426612):
      static :
        warning("Declaration of " & "lv_fs_dir_t" &
            " exists but with different size")
    lv_fs_dir_t
  else:
    lv_fs_dir_t_570426612)
  lv_dropdown_list_t_570427017 = (when declared(lv_dropdown_list_t):
    when ownSizeof(lv_dropdown_list_t) != ownSizeof(lv_dropdown_list_t_570427016):
      static :
        warning("Declaration of " & "lv_dropdown_list_t" &
            " exists but with different size")
    lv_dropdown_list_t
  else:
    lv_dropdown_list_t_570427016)
  struct_lv_font_t_570426491 = (when declared(struct_lv_font_t):
    when ownSizeof(struct_lv_font_t) != ownSizeof(struct_lv_font_t_570426490):
      static :
        warning("Declaration of " & "struct_lv_font_t" &
            " exists but with different size")
    struct_lv_font_t
  else:
    struct_lv_font_t_570426490)
  struct_lv_animimg_t_570427051 = (when declared(struct_lv_animimg_t):
    when ownSizeof(struct_lv_animimg_t) != ownSizeof(struct_lv_animimg_t_570427050):
      static :
        warning("Declaration of " & "struct_lv_animimg_t" &
            " exists but with different size")
    struct_lv_animimg_t
  else:
    struct_lv_animimg_t_570427050)
  lv_style_t_570426579 = (when declared(lv_style_t):
    when ownSizeof(lv_style_t) != ownSizeof(lv_style_t_570426578):
      static :
        warning("Declaration of " & "lv_style_t" &
            " exists but with different size")
    lv_style_t
  else:
    lv_style_t_570426578)
  lv_img_decoder_read_line_f_t_570426625 = (when declared(
      lv_img_decoder_read_line_f_t):
    when ownSizeof(lv_img_decoder_read_line_f_t) !=
        ownSizeof(lv_img_decoder_read_line_f_t_570426624):
      static :
        warning("Declaration of " & "lv_img_decoder_read_line_f_t" &
            " exists but with different size")
    lv_img_decoder_read_line_f_t
  else:
    lv_img_decoder_read_line_f_t_570426624)
  lv_sqrt_res_t_570426423 = (when declared(lv_sqrt_res_t):
    when ownSizeof(lv_sqrt_res_t) != ownSizeof(lv_sqrt_res_t_570426422):
      static :
        warning("Declaration of " & "lv_sqrt_res_t" &
            " exists but with different size")
    lv_sqrt_res_t
  else:
    lv_sqrt_res_t_570426422)
  lv_color_int_t_570426515 = (when declared(lv_color_int_t):
    when ownSizeof(lv_color_int_t) != ownSizeof(lv_color_int_t_570426514):
      static :
        warning("Declaration of " & "lv_color_int_t" &
            " exists but with different size")
    lv_color_int_t
  else:
    lv_color_int_t_570426514)
  enum_lv_scr_load_anim_t_570426889 = (when declared(enum_lv_scr_load_anim_t):
    when ownSizeof(enum_lv_scr_load_anim_t) !=
        ownSizeof(enum_lv_scr_load_anim_t_570426888):
      static :
        warning("Declaration of " & "enum_lv_scr_load_anim_t" &
            " exists but with different size")
    enum_lv_scr_load_anim_t
  else:
    enum_lv_scr_load_anim_t_570426888)
  lv_indev_state_t_570426769 = (when declared(lv_indev_state_t):
    when ownSizeof(lv_indev_state_t) != ownSizeof(lv_indev_state_t_570426768):
      static :
        warning("Declaration of " & "lv_indev_state_t" &
            " exists but with different size")
    lv_indev_state_t
  else:
    lv_indev_state_t_570426768)
  lv_slider_mode_t_570426989 = (when declared(lv_slider_mode_t):
    when ownSizeof(lv_slider_mode_t) != ownSizeof(lv_slider_mode_t_570426988):
      static :
        warning("Declaration of " & "lv_slider_mode_t" &
            " exists but with different size")
    lv_slider_mode_t
  else:
    lv_slider_mode_t_570426988)
  lv_grad_dir_t_570426547 = (when declared(lv_grad_dir_t):
    when ownSizeof(lv_grad_dir_t) != ownSizeof(lv_grad_dir_t_570426546):
      static :
        warning("Declaration of " & "lv_grad_dir_t" &
            " exists but with different size")
    lv_grad_dir_t
  else:
    lv_grad_dir_t_570426546)
  enum_lv_slider_draw_part_type_t_570426995 = (when declared(
      enum_lv_slider_draw_part_type_t):
    when ownSizeof(enum_lv_slider_draw_part_type_t) !=
        ownSizeof(enum_lv_slider_draw_part_type_t_570426994):
      static :
        warning("Declaration of " & "enum_lv_slider_draw_part_type_t" &
            " exists but with different size")
    enum_lv_slider_draw_part_type_t
  else:
    enum_lv_slider_draw_part_type_t_570426994)
  lv_obj_draw_part_dsc_t_570426835 = (when declared(lv_obj_draw_part_dsc_t):
    when ownSizeof(lv_obj_draw_part_dsc_t) != ownSizeof(lv_obj_draw_part_dsc_t_570426834):
      static :
        warning("Declaration of " & "lv_obj_draw_part_dsc_t" &
            " exists but with different size")
    lv_obj_draw_part_dsc_t
  else:
    lv_obj_draw_part_dsc_t_570426834)
  lv_menu_load_page_event_data_t_570427103 = (when declared(
      lv_menu_load_page_event_data_t):
    when ownSizeof(lv_menu_load_page_event_data_t) !=
        ownSizeof(lv_menu_load_page_event_data_t_570427102):
      static :
        warning("Declaration of " & "lv_menu_load_page_event_data_t" &
            " exists but with different size")
    lv_menu_load_page_event_data_t
  else:
    lv_menu_load_page_event_data_t_570427102)
  struct_lv_arc_t_570426925 = (when declared(struct_lv_arc_t):
    when ownSizeof(struct_lv_arc_t) != ownSizeof(struct_lv_arc_t_570426924):
      static :
        warning("Declaration of " & "struct_lv_arc_t" &
            " exists but with different size")
    struct_lv_arc_t
  else:
    struct_lv_arc_t_570426924)
  struct_lv_vaformat_t_570426461 = (when declared(struct_lv_vaformat_t):
    when ownSizeof(struct_lv_vaformat_t) != ownSizeof(struct_lv_vaformat_t_570426460):
      static :
        warning("Declaration of " & "struct_lv_vaformat_t" &
            " exists but with different size")
    struct_lv_vaformat_t
  else:
    struct_lv_vaformat_t_570426460)
  lv_blend_mode_t_570426541 = (when declared(lv_blend_mode_t):
    when ownSizeof(lv_blend_mode_t) != ownSizeof(lv_blend_mode_t_570426540):
      static :
        warning("Declaration of " & "lv_blend_mode_t" &
            " exists but with different size")
    lv_blend_mode_t
  else:
    lv_blend_mode_t_570426540)
  lv_layout_dsc_t_570426643 = (when declared(lv_layout_dsc_t):
    when ownSizeof(lv_layout_dsc_t) != ownSizeof(lv_layout_dsc_t_570426642):
      static :
        warning("Declaration of " & "lv_layout_dsc_t" &
            " exists but with different size")
    lv_layout_dsc_t
  else:
    lv_layout_dsc_t_570426642)
  lv_cover_res_t_570426825 = (when declared(lv_cover_res_t):
    when ownSizeof(lv_cover_res_t) != ownSizeof(lv_cover_res_t_570426824):
      static :
        warning("Declaration of " & "lv_cover_res_t" &
            " exists but with different size")
    lv_cover_res_t
  else:
    lv_cover_res_t_570426824)
  lv_btnmatrix_draw_part_type_t_570427009 = (when declared(
      lv_btnmatrix_draw_part_type_t):
    when ownSizeof(lv_btnmatrix_draw_part_type_t) !=
        ownSizeof(lv_btnmatrix_draw_part_type_t_570427008):
      static :
        warning("Declaration of " & "lv_btnmatrix_draw_part_type_t" &
            " exists but with different size")
    lv_btnmatrix_draw_part_type_t
  else:
    lv_btnmatrix_draw_part_type_t_570427008)
  lv_color_filter_cb_t_570426523 = (when declared(lv_color_filter_cb_t):
    when ownSizeof(lv_color_filter_cb_t) != ownSizeof(lv_color_filter_cb_t_570426522):
      static :
        warning("Declaration of " & "lv_color_filter_cb_t" &
            " exists but with different size")
    lv_color_filter_cb_t
  else:
    lv_color_filter_cb_t_570426522)
  struct_lv_indev_t_570426783 = (when declared(struct_lv_indev_t):
    when ownSizeof(struct_lv_indev_t) != ownSizeof(struct_lv_indev_t_570426782):
      static :
        warning("Declaration of " & "struct_lv_indev_t" &
            " exists but with different size")
    struct_lv_indev_t
  else:
    struct_lv_indev_t_570426782)
  struct_lv_anim_t_570426443 = (when declared(struct_lv_anim_t):
    when ownSizeof(struct_lv_anim_t) != ownSizeof(struct_lv_anim_t_570426442):
      static :
        warning("Declaration of " & "struct_lv_anim_t" &
            " exists but with different size")
    struct_lv_anim_t
  else:
    struct_lv_anim_t_570426442)
  lv_obj_class_t_570426849 = (when declared(lv_obj_class_t):
    when ownSizeof(lv_obj_class_t) != ownSizeof(lv_obj_class_t_570426848):
      static :
        warning("Declaration of " & "lv_obj_class_t" &
            " exists but with different size")
    lv_obj_class_t
  else:
    lv_obj_class_t_570426848)
  struct_lv_img_decoder_t_570426619 = (when declared(struct_lv_img_decoder_t):
    when ownSizeof(struct_lv_img_decoder_t) !=
        ownSizeof(struct_lv_img_decoder_t_570426618):
      static :
        warning("Declaration of " & "struct_lv_img_decoder_t" &
            " exists but with different size")
    struct_lv_img_decoder_t
  else:
    struct_lv_img_decoder_t_570426618)
  lv_calendar_date_t_570427059 = (when declared(lv_calendar_date_t):
    when ownSizeof(lv_calendar_date_t) != ownSizeof(lv_calendar_date_t_570427058):
      static :
        warning("Declaration of " & "lv_calendar_date_t" &
            " exists but with different size")
    lv_calendar_date_t
  else:
    lv_calendar_date_t_570427058)
  lv_gradient_stop_t_570426553 = (when declared(lv_gradient_stop_t):
    when ownSizeof(lv_gradient_stop_t) != ownSizeof(lv_gradient_stop_t_570426552):
      static :
        warning("Declaration of " & "lv_gradient_stop_t" &
            " exists but with different size")
    lv_gradient_stop_t
  else:
    lv_gradient_stop_t_570426552)
  lv_flex_flow_t_570427043 = (when declared(lv_flex_flow_t):
    when ownSizeof(lv_flex_flow_t) != ownSizeof(lv_flex_flow_t_570427042):
      static :
        warning("Declaration of " & "lv_flex_flow_t" &
            " exists but with different size")
    lv_flex_flow_t
  else:
    lv_flex_flow_t_570427042)
  struct_lv_img_header_t_570426583 = (when declared(struct_lv_img_header_t):
    when ownSizeof(struct_lv_img_header_t) != ownSizeof(struct_lv_img_header_t_570426582):
      static :
        warning("Declaration of " & "struct_lv_img_header_t" &
            " exists but with different size")
    struct_lv_img_header_t
  else:
    struct_lv_img_header_t_570426582)
  lv_chart_cursor_t_570427077 = (when declared(lv_chart_cursor_t):
    when ownSizeof(lv_chart_cursor_t) != ownSizeof(lv_chart_cursor_t_570427076):
      static :
        warning("Declaration of " & "lv_chart_cursor_t" &
            " exists but with different size")
    lv_chart_cursor_t
  else:
    lv_chart_cursor_t_570427076)
  lv_led_t_570427167 = (when declared(lv_led_t):
    when ownSizeof(lv_led_t) != ownSizeof(lv_led_t_570427166):
      static :
        warning("Declaration of " & "lv_led_t" &
            " exists but with different size")
    lv_led_t
  else:
    lv_led_t_570427166)
  lv_anim_get_value_cb_t_570426453 = (when declared(lv_anim_get_value_cb_t):
    when ownSizeof(lv_anim_get_value_cb_t) != ownSizeof(lv_anim_get_value_cb_t_570426452):
      static :
        warning("Declaration of " & "lv_anim_get_value_cb_t" &
            " exists but with different size")
    lv_anim_get_value_cb_t
  else:
    lv_anim_get_value_cb_t_570426452)
  struct_lv_color_hsv_t_570426517 = (when declared(struct_lv_color_hsv_t):
    when ownSizeof(struct_lv_color_hsv_t) != ownSizeof(struct_lv_color_hsv_t_570426516):
      static :
        warning("Declaration of " & "struct_lv_color_hsv_t" &
            " exists but with different size")
    struct_lv_color_hsv_t
  else:
    struct_lv_color_hsv_t_570426516)
  lv_event_cb_t_570426857 = (when declared(lv_event_cb_t):
    when ownSizeof(lv_event_cb_t) != ownSizeof(lv_event_cb_t_570426856):
      static :
        warning("Declaration of " & "lv_event_cb_t" &
            " exists but with different size")
    lv_event_cb_t
  else:
    lv_event_cb_t_570426856)
  struct_lv_menu_load_page_event_data_t_570427101 = (when declared(
      struct_lv_menu_load_page_event_data_t):
    when ownSizeof(struct_lv_menu_load_page_event_data_t) !=
        ownSizeof(struct_lv_menu_load_page_event_data_t_570427100):
      static :
        warning("Declaration of " & "struct_lv_menu_load_page_event_data_t" &
            " exists but with different size")
    struct_lv_menu_load_page_event_data_t
  else:
    struct_lv_menu_load_page_event_data_t_570427100)
  lv_table_t_570426961 = (when declared(lv_table_t):
    when ownSizeof(lv_table_t) != ownSizeof(lv_table_t_570426960):
      static :
        warning("Declaration of " & "lv_table_t" &
            " exists but with different size")
    lv_table_t
  else:
    lv_table_t_570426960)
  struct_lv_mem_buf_t_570426429 = (when declared(struct_lv_mem_buf_t):
    when ownSizeof(struct_lv_mem_buf_t) != ownSizeof(struct_lv_mem_buf_t_570426428):
      static :
        warning("Declaration of " & "struct_lv_mem_buf_t" &
            " exists but with different size")
    struct_lv_mem_buf_t
  else:
    struct_lv_mem_buf_t_570426428)
  lv_anim_enable_t_570426439 = (when declared(lv_anim_enable_t):
    when ownSizeof(lv_anim_enable_t) != ownSizeof(lv_anim_enable_t_570426438):
      static :
        warning("Declaration of " & "lv_anim_enable_t" &
            " exists but with different size")
    lv_anim_enable_t
  else:
    lv_anim_enable_t_570426438)
  lv_fs_file_cache_t_570426605 = (when declared(lv_fs_file_cache_t):
    when ownSizeof(lv_fs_file_cache_t) != ownSizeof(lv_fs_file_cache_t_570426604):
      static :
        warning("Declaration of " & "lv_fs_file_cache_t" &
            " exists but with different size")
    lv_fs_file_cache_t
  else:
    lv_fs_file_cache_t_570426604)
  struct_lv_obj_spec_attr_t_570426879 = (when declared(struct_lv_obj_spec_attr_t):
    when ownSizeof(struct_lv_obj_spec_attr_t) !=
        ownSizeof(struct_lv_obj_spec_attr_t_570426878):
      static :
        warning("Declaration of " & "struct_lv_obj_spec_attr_t" &
            " exists but with different size")
    struct_lv_obj_spec_attr_t
  else:
    struct_lv_obj_spec_attr_t_570426878)
  lv_table_cell_t_570426957 = (when declared(lv_table_cell_t):
    when ownSizeof(lv_table_cell_t) != ownSizeof(lv_table_cell_t_570426956):
      static :
        warning("Declaration of " & "lv_table_cell_t" &
            " exists but with different size")
    lv_table_cell_t
  else:
    lv_table_cell_t_570426956)
  struct_lv_point_t_570426469 = (when declared(struct_lv_point_t):
    when ownSizeof(struct_lv_point_t) != ownSizeof(struct_lv_point_t_570426468):
      static :
        warning("Declaration of " & "struct_lv_point_t" &
            " exists but with different size")
    struct_lv_point_t
  else:
    struct_lv_point_t_570426468)
  lv_label_long_mode_t_570426943 = (when declared(lv_label_long_mode_t):
    when ownSizeof(lv_label_long_mode_t) != ownSizeof(lv_label_long_mode_t_570426942):
      static :
        warning("Declaration of " & "lv_label_long_mode_t" &
            " exists but with different size")
    lv_label_long_mode_t
  else:
    lv_label_long_mode_t_570426942)
  struct_lv_led_t_570427165 = (when declared(struct_lv_led_t):
    when ownSizeof(struct_lv_led_t) != ownSizeof(struct_lv_led_t_570427164):
      static :
        warning("Declaration of " & "struct_lv_led_t" &
            " exists but with different size")
    struct_lv_led_t
  else:
    struct_lv_led_t_570427164)
  struct_lv_msgbox_t_570427117 = (when declared(struct_lv_msgbox_t):
    when ownSizeof(struct_lv_msgbox_t) != ownSizeof(struct_lv_msgbox_t_570427116):
      static :
        warning("Declaration of " & "struct_lv_msgbox_t" &
            " exists but with different size")
    struct_lv_msgbox_t
  else:
    struct_lv_msgbox_t_570427116)
  struct_lv_grad_dsc_t_570426555 = (when declared(struct_lv_grad_dsc_t):
    when ownSizeof(struct_lv_grad_dsc_t) != ownSizeof(struct_lv_grad_dsc_t_570426554):
      static :
        warning("Declaration of " & "struct_lv_grad_dsc_t" &
            " exists but with different size")
    struct_lv_grad_dsc_t
  else:
    struct_lv_grad_dsc_t_570426554)
  lv_style_res_t_570426567 = (when declared(lv_style_res_t):
    when ownSizeof(lv_style_res_t) != ownSizeof(lv_style_res_t_570426566):
      static :
        warning("Declaration of " & "lv_style_res_t" &
            " exists but with different size")
    lv_style_res_t
  else:
    lv_style_res_t_570426566)
  struct_lv_hit_test_info_t_570426859 = (when declared(struct_lv_hit_test_info_t):
    when ownSizeof(struct_lv_hit_test_info_t) !=
        ownSizeof(struct_lv_hit_test_info_t_570426858):
      static :
        warning("Declaration of " & "struct_lv_hit_test_info_t" &
            " exists but with different size")
    struct_lv_hit_test_info_t
  else:
    struct_lv_hit_test_info_t_570426858)
  lv_span_t_570427187 = (when declared(lv_span_t):
    when ownSizeof(lv_span_t) != ownSizeof(lv_span_t_570427186):
      static :
        warning("Declaration of " & "lv_span_t" &
            " exists but with different size")
    lv_span_t
  else:
    lv_span_t_570427186)
  struct_lv_draw_mask_radius_circle_dsc_t_570426703 = (when declared(
      struct_lv_draw_mask_radius_circle_dsc_t):
    when ownSizeof(struct_lv_draw_mask_radius_circle_dsc_t) !=
        ownSizeof(struct_lv_draw_mask_radius_circle_dsc_t_570426702):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_radius_circle_dsc_t" &
            " exists but with different size")
    struct_lv_draw_mask_radius_circle_dsc_t
  else:
    struct_lv_draw_mask_radius_circle_dsc_t_570426702)
  lv_img_size_mode_t_570426941 = (when declared(lv_img_size_mode_t):
    when ownSizeof(lv_img_size_mode_t) != ownSizeof(lv_img_size_mode_t_570426940):
      static :
        warning("Declaration of " & "lv_img_size_mode_t" &
            " exists but with different size")
    lv_img_size_mode_t
  else:
    lv_img_size_mode_t_570426940)
  struct_lv_checkbox_t_570426967 = (when declared(struct_lv_checkbox_t):
    when ownSizeof(struct_lv_checkbox_t) != ownSizeof(struct_lv_checkbox_t_570426966):
      static :
        warning("Declaration of " & "struct_lv_checkbox_t" &
            " exists but with different size")
    struct_lv_checkbox_t
  else:
    struct_lv_checkbox_t_570426966)
  lv_hit_test_info_t_570426861 = (when declared(lv_hit_test_info_t):
    when ownSizeof(lv_hit_test_info_t) != ownSizeof(lv_hit_test_info_t_570426860):
      static :
        warning("Declaration of " & "lv_hit_test_info_t" &
            " exists but with different size")
    lv_hit_test_info_t
  else:
    lv_hit_test_info_t_570426860)
  struct_lv_table_cell_t_570426955 = (when declared(struct_lv_table_cell_t):
    when ownSizeof(struct_lv_table_cell_t) != ownSizeof(struct_lv_table_cell_t_570426954):
      static :
        warning("Declaration of " & "struct_lv_table_cell_t" &
            " exists but with different size")
    struct_lv_table_cell_t
  else:
    struct_lv_table_cell_t_570426954)
  lv_msgbox_t_570427119 = (when declared(lv_msgbox_t):
    when ownSizeof(lv_msgbox_t) != ownSizeof(lv_msgbox_t_570427118):
      static :
        warning("Declaration of " & "lv_msgbox_t" &
            " exists but with different size")
    lv_msgbox_t
  else:
    lv_msgbox_t_570427118)
  lv_draw_arc_dsc_t_570426675 = (when declared(lv_draw_arc_dsc_t):
    when ownSizeof(lv_draw_arc_dsc_t) != ownSizeof(lv_draw_arc_dsc_t_570426674):
      static :
        warning("Declaration of " & "lv_draw_arc_dsc_t" &
            " exists but with different size")
    lv_draw_arc_dsc_t
  else:
    lv_draw_arc_dsc_t_570426674)
  lv_spangroup_t_570427191 = (when declared(lv_spangroup_t):
    when ownSizeof(lv_spangroup_t) != ownSizeof(lv_spangroup_t_570427190):
      static :
        warning("Declaration of " & "lv_spangroup_t" &
            " exists but with different size")
    lv_spangroup_t
  else:
    lv_spangroup_t_570427190)
  union_lv_color1_t_570426499 = (when declared(union_lv_color1_t):
    when ownSizeof(union_lv_color1_t) != ownSizeof(union_lv_color1_t_570426498):
      static :
        warning("Declaration of " & "union_lv_color1_t" &
            " exists but with different size")
    union_lv_color1_t
  else:
    union_lv_color1_t_570426498)
  lv_img_decoder_t_570426629 = (when declared(lv_img_decoder_t):
    when ownSizeof(lv_img_decoder_t) != ownSizeof(lv_img_decoder_t_570426628):
      static :
        warning("Declaration of " & "lv_img_decoder_t" &
            " exists but with different size")
    lv_img_decoder_t
  else:
    lv_img_decoder_t_570426628)
  lv_draw_img_dsc_t_570426667 = (when declared(lv_draw_img_dsc_t):
    when ownSizeof(lv_draw_img_dsc_t) != ownSizeof(lv_draw_img_dsc_t_570426666):
      static :
        warning("Declaration of " & "lv_draw_img_dsc_t" &
            " exists but with different size")
    lv_draw_img_dsc_t
  else:
    lv_draw_img_dsc_t_570426666)
  lv_meter_t_570427133 = (when declared(lv_meter_t):
    when ownSizeof(lv_meter_t) != ownSizeof(lv_meter_t_570427132):
      static :
        warning("Declaration of " & "lv_meter_t" &
            " exists but with different size")
    lv_meter_t
  else:
    lv_meter_t_570427132)
  struct_lv_table_t_570426959 = (when declared(struct_lv_table_t):
    when ownSizeof(struct_lv_table_t) != ownSizeof(struct_lv_table_t_570426958):
      static :
        warning("Declaration of " & "struct_lv_table_t" &
            " exists but with different size")
    struct_lv_table_t
  else:
    struct_lv_table_t_570426958)
  lv_menu_page_t_570427115 = (when declared(lv_menu_page_t):
    when ownSizeof(lv_menu_page_t) != ownSizeof(lv_menu_page_t_570427114):
      static :
        warning("Declaration of " & "lv_menu_page_t" &
            " exists but with different size")
    lv_menu_page_t
  else:
    lv_menu_page_t_570427114)
  lv_img_t_570426939 = (when declared(lv_img_t):
    when ownSizeof(lv_img_t) != ownSizeof(lv_img_t_570426938):
      static :
        warning("Declaration of " & "lv_img_t" &
            " exists but with different size")
    lv_img_t
  else:
    lv_img_t_570426938)
  lv_fs_file_t_570426609 = (when declared(lv_fs_file_t):
    when ownSizeof(lv_fs_file_t) != ownSizeof(lv_fs_file_t_570426608):
      static :
        warning("Declaration of " & "lv_fs_file_t" &
            " exists but with different size")
    lv_fs_file_t
  else:
    lv_fs_file_t_570426608)
  lv_palette_t_570426531 = (when declared(lv_palette_t):
    when ownSizeof(lv_palette_t) != ownSizeof(lv_palette_t_570426530):
      static :
        warning("Declaration of " & "lv_palette_t" &
            " exists but with different size")
    lv_palette_t
  else:
    lv_palette_t_570426530)
  lv_async_cb_t_570426435 = (when declared(lv_async_cb_t):
    when ownSizeof(lv_async_cb_t) != ownSizeof(lv_async_cb_t_570426434):
      static :
        warning("Declaration of " & "lv_async_cb_t" &
            " exists but with different size")
    lv_async_cb_t
  else:
    lv_async_cb_t_570426434)
  lv_bar_mode_t_570426975 = (when declared(lv_bar_mode_t):
    when ownSizeof(lv_bar_mode_t) != ownSizeof(lv_bar_mode_t_570426974):
      static :
        warning("Declaration of " & "lv_bar_mode_t" &
            " exists but with different size")
    lv_bar_mode_t
  else:
    lv_bar_mode_t_570426974)
  struct_lv_draw_ctx_t_570426655 = (when declared(struct_lv_draw_ctx_t):
    when ownSizeof(struct_lv_draw_ctx_t) != ownSizeof(struct_lv_draw_ctx_t_570426654):
      static :
        warning("Declaration of " & "struct_lv_draw_ctx_t" &
            " exists but with different size")
    struct_lv_draw_ctx_t
  else:
    struct_lv_draw_ctx_t_570426654)
  struct_lv_draw_mask_t_570426731 = (when declared(struct_lv_draw_mask_t):
    when ownSizeof(struct_lv_draw_mask_t) != ownSizeof(struct_lv_draw_mask_t_570426730):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_t" &
            " exists but with different size")
    struct_lv_draw_mask_t
  else:
    struct_lv_draw_mask_t_570426730)
  lv_align_t_570426477 = (when declared(lv_align_t):
    when ownSizeof(lv_align_t) != ownSizeof(lv_align_t_570426476):
      static :
        warning("Declaration of " & "lv_align_t" &
            " exists but with different size")
    lv_align_t
  else:
    lv_align_t_570426476)
  lv_font_subpx_t_570426495 = (when declared(lv_font_subpx_t):
    when ownSizeof(lv_font_subpx_t) != ownSizeof(lv_font_subpx_t_570426494):
      static :
        warning("Declaration of " & "lv_font_subpx_t" &
            " exists but with different size")
    lv_font_subpx_t
  else:
    lv_font_subpx_t_570426494)
  struct_lv_btnmatrix_t_570427003 = (when declared(struct_lv_btnmatrix_t):
    when ownSizeof(struct_lv_btnmatrix_t) != ownSizeof(struct_lv_btnmatrix_t_570427002):
      static :
        warning("Declaration of " & "struct_lv_btnmatrix_t" &
            " exists but with different size")
    struct_lv_btnmatrix_t
  else:
    struct_lv_btnmatrix_t_570427002)
  struct_lv_obj_t_570426639 = (when declared(struct_lv_obj_t):
    when ownSizeof(struct_lv_obj_t) != ownSizeof(struct_lv_obj_t_570426638):
      static :
        warning("Declaration of " & "struct_lv_obj_t" &
            " exists but with different size")
    struct_lv_obj_t
  else:
    struct_lv_obj_t_570426638)
  enum_lv_checkbox_draw_part_type_t_570426971 = (when declared(
      enum_lv_checkbox_draw_part_type_t):
    when ownSizeof(enum_lv_checkbox_draw_part_type_t) !=
        ownSizeof(enum_lv_checkbox_draw_part_type_t_570426970):
      static :
        warning("Declaration of " & "enum_lv_checkbox_draw_part_type_t" &
            " exists but with different size")
    enum_lv_checkbox_draw_part_type_t
  else:
    enum_lv_checkbox_draw_part_type_t_570426970)
  lv_span_mode_t_570427183 = (when declared(lv_span_mode_t):
    when ownSizeof(lv_span_mode_t) != ownSizeof(lv_span_mode_t_570427182):
      static :
        warning("Declaration of " & "lv_span_mode_t" &
            " exists but with different size")
    lv_span_mode_t
  else:
    lv_span_mode_t_570427182)
  lv_grad_t_570426649 = (when declared(lv_grad_t):
    when ownSizeof(lv_grad_t) != ownSizeof(lv_grad_t_570426648):
      static :
        warning("Declaration of " & "lv_grad_t" &
            " exists but with different size")
    lv_grad_t
  else:
    lv_grad_t_570426648)
  lv_win_t_570427157 = (when declared(lv_win_t):
    when ownSizeof(lv_win_t) != ownSizeof(lv_win_t_570427156):
      static :
        warning("Declaration of " & "lv_win_t" &
            " exists but with different size")
    lv_win_t
  else:
    lv_win_t_570427156)
  lv_timer_t_570426419 = (when declared(lv_timer_t):
    when ownSizeof(lv_timer_t) != ownSizeof(lv_timer_t_570426418):
      static :
        warning("Declaration of " & "lv_timer_t" &
            " exists but with different size")
    lv_timer_t
  else:
    lv_timer_t_570426418)
  struct_lv_indev_drv_t_570426775 = (when declared(struct_lv_indev_drv_t):
    when ownSizeof(struct_lv_indev_drv_t) != ownSizeof(struct_lv_indev_drv_t_570426774):
      static :
        warning("Declaration of " & "struct_lv_indev_drv_t" &
            " exists but with different size")
    struct_lv_indev_drv_t
  else:
    struct_lv_indev_drv_t_570426774)
  lv_dir_t_570426479 = (when declared(lv_dir_t):
    when ownSizeof(lv_dir_t) != ownSizeof(lv_dir_t_570426478):
      static :
        warning("Declaration of " & "lv_dir_t" &
            " exists but with different size")
    lv_dir_t
  else:
    lv_dir_t_570426478)
  enum_lv_style_state_cmp_t_570426809 = (when declared(enum_lv_style_state_cmp_t):
    when ownSizeof(enum_lv_style_state_cmp_t) !=
        ownSizeof(enum_lv_style_state_cmp_t_570426808):
      static :
        warning("Declaration of " & "enum_lv_style_state_cmp_t" &
            " exists but with different size")
    enum_lv_style_state_cmp_t
  else:
    enum_lv_style_state_cmp_t_570426808)
  lv_slider_t_570426993 = (when declared(lv_slider_t):
    when ownSizeof(lv_slider_t) != ownSizeof(lv_slider_t_570426992):
      static :
        warning("Declaration of " & "lv_slider_t" &
            " exists but with different size")
    lv_slider_t
  else:
    lv_slider_t_570426992)
  lv_meter_indicator_type_t_570427125 = (when declared(lv_meter_indicator_type_t):
    when ownSizeof(lv_meter_indicator_type_t) !=
        ownSizeof(lv_meter_indicator_type_t_570427124):
      static :
        warning("Declaration of " & "lv_meter_indicator_type_t" &
            " exists but with different size")
    lv_meter_indicator_type_t
  else:
    lv_meter_indicator_type_t_570427124)
  lv_scrollbar_mode_t_570426805 = (when declared(lv_scrollbar_mode_t):
    when ownSizeof(lv_scrollbar_mode_t) != ownSizeof(lv_scrollbar_mode_t_570426804):
      static :
        warning("Declaration of " & "lv_scrollbar_mode_t" &
            " exists but with different size")
    lv_scrollbar_mode_t
  else:
    lv_scrollbar_mode_t_570426804)
  lv_line_t_570426951 = (when declared(lv_line_t):
    when ownSizeof(lv_line_t) != ownSizeof(lv_line_t_570426950):
      static :
        warning("Declaration of " & "lv_line_t" &
            " exists but with different size")
    lv_line_t
  else:
    lv_line_t_570426950)
  lv_meter_scale_t_570427123 = (when declared(lv_meter_scale_t):
    when ownSizeof(lv_meter_scale_t) != ownSizeof(lv_meter_scale_t_570427122):
      static :
        warning("Declaration of " & "lv_meter_scale_t" &
            " exists but with different size")
    lv_meter_scale_t
  else:
    lv_meter_scale_t_570427122)
  lv_obj_class_editable_t_570426839 = (when declared(lv_obj_class_editable_t):
    when ownSizeof(lv_obj_class_editable_t) !=
        ownSizeof(lv_obj_class_editable_t_570426838):
      static :
        warning("Declaration of " & "lv_obj_class_editable_t" &
            " exists but with different size")
    lv_obj_class_editable_t
  else:
    lv_obj_class_editable_t_570426838)
  lv_chart_draw_part_type_t_570427089 = (when declared(lv_chart_draw_part_type_t):
    when ownSizeof(lv_chart_draw_part_type_t) !=
        ownSizeof(lv_chart_draw_part_type_t_570427088):
      static :
        warning("Declaration of " & "lv_chart_draw_part_type_t" &
            " exists but with different size")
    lv_chart_draw_part_type_t
  else:
    lv_chart_draw_part_type_t_570427088)
  lv_obj_flag_t_570426793 = (when declared(lv_obj_flag_t):
    when ownSizeof(lv_obj_flag_t) != ownSizeof(lv_obj_flag_t_570426792):
      static :
        warning("Declaration of " & "lv_obj_flag_t" &
            " exists but with different size")
    lv_obj_flag_t
  else:
    lv_obj_flag_t_570426792)
  enum_lv_obj_draw_part_type_t_570426795 = (when declared(
      enum_lv_obj_draw_part_type_t):
    when ownSizeof(enum_lv_obj_draw_part_type_t) !=
        ownSizeof(enum_lv_obj_draw_part_type_t_570426794):
      static :
        warning("Declaration of " & "enum_lv_obj_draw_part_type_t" &
            " exists but with different size")
    enum_lv_obj_draw_part_type_t
  else:
    enum_lv_obj_draw_part_type_t_570426794)
  lv_anim_t_570426457 = (when declared(lv_anim_t):
    when ownSizeof(lv_anim_t) != ownSizeof(lv_anim_t_570426456):
      static :
        warning("Declaration of " & "lv_anim_t" &
            " exists but with different size")
    lv_anim_t
  else:
    lv_anim_t_570426456)
  lv_calendar_t_570427063 = (when declared(lv_calendar_t):
    when ownSizeof(lv_calendar_t) != ownSizeof(lv_calendar_t_570427062):
      static :
        warning("Declaration of " & "lv_calendar_t" &
            " exists but with different size")
    lv_calendar_t
  else:
    lv_calendar_t_570427062)
  struct_lv_font_fmt_txt_glyph_cache_t_570426915 = (when declared(
      struct_lv_font_fmt_txt_glyph_cache_t):
    when ownSizeof(struct_lv_font_fmt_txt_glyph_cache_t) !=
        ownSizeof(struct_lv_font_fmt_txt_glyph_cache_t_570426914):
      static :
        warning("Declaration of " & "struct_lv_font_fmt_txt_glyph_cache_t" &
            " exists but with different size")
    struct_lv_font_fmt_txt_glyph_cache_t
  else:
    struct_lv_font_fmt_txt_glyph_cache_t_570426914)
  struct_lv_calendar_t_570427061 = (when declared(struct_lv_calendar_t):
    when ownSizeof(struct_lv_calendar_t) != ownSizeof(struct_lv_calendar_t_570427060):
      static :
        warning("Declaration of " & "struct_lv_calendar_t" &
            " exists but with different size")
    struct_lv_calendar_t
  else:
    struct_lv_calendar_t_570427060)
  lv_dither_mode_t_570426549 = (when declared(lv_dither_mode_t):
    when ownSizeof(lv_dither_mode_t) != ownSizeof(lv_dither_mode_t_570426548):
      static :
        warning("Declaration of " & "lv_dither_mode_t" &
            " exists but with different size")
    lv_dither_mode_t
  else:
    lv_dither_mode_t_570426548)
  struct_lv_menu_page_t_570427113 = (when declared(struct_lv_menu_page_t):
    when ownSizeof(struct_lv_menu_page_t) != ownSizeof(struct_lv_menu_page_t_570427112):
      static :
        warning("Declaration of " & "struct_lv_menu_page_t" &
            " exists but with different size")
    struct_lv_menu_page_t
  else:
    struct_lv_menu_page_t_570427112)
  lv_colorwheel_t_570427163 = (when declared(lv_colorwheel_t):
    when ownSizeof(lv_colorwheel_t) != ownSizeof(lv_colorwheel_t_570427162):
      static :
        warning("Declaration of " & "lv_colorwheel_t" &
            " exists but with different size")
    lv_colorwheel_t
  else:
    lv_colorwheel_t_570427162)
  struct_lv_font_glyph_dsc_t_570426489 = (when declared(
      struct_lv_font_glyph_dsc_t):
    when ownSizeof(struct_lv_font_glyph_dsc_t) !=
        ownSizeof(struct_lv_font_glyph_dsc_t_570426488):
      static :
        warning("Declaration of " & "struct_lv_font_glyph_dsc_t" &
            " exists but with different size")
    struct_lv_font_glyph_dsc_t
  else:
    struct_lv_font_glyph_dsc_t_570426488)
  union_lv_color16_t_570426507 = (when declared(union_lv_color16_t):
    when ownSizeof(union_lv_color16_t) != ownSizeof(union_lv_color16_t_570426506):
      static :
        warning("Declaration of " & "union_lv_color16_t" &
            " exists but with different size")
    union_lv_color16_t
  else:
    union_lv_color16_t_570426506)
  union_lv_style_value_t_570426559 = (when declared(union_lv_style_value_t):
    when ownSizeof(union_lv_style_value_t) != ownSizeof(union_lv_style_value_t_570426558):
      static :
        warning("Declaration of " & "union_lv_style_value_t" &
            " exists but with different size")
    union_lv_style_value_t
  else:
    union_lv_style_value_t_570426558)
  struct_lv_draw_mask_map_param_t_570426717 = (when declared(
      struct_lv_draw_mask_map_param_t):
    when ownSizeof(struct_lv_draw_mask_map_param_t) !=
        ownSizeof(struct_lv_draw_mask_map_param_t_570426716):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_map_param_t" &
            " exists but with different size")
    struct_lv_draw_mask_map_param_t
  else:
    struct_lv_draw_mask_map_param_t_570426716)
  struct_lv_draw_mask_angle_param_t_570426699 = (when declared(
      struct_lv_draw_mask_angle_param_t):
    when ownSizeof(struct_lv_draw_mask_angle_param_t) !=
        ownSizeof(struct_lv_draw_mask_angle_param_t_570426698):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_angle_param_t" &
            " exists but with different size")
    struct_lv_draw_mask_angle_param_t
  else:
    struct_lv_draw_mask_angle_param_t_570426698)
  enum_lv_obj_tree_walk_res_t_570426799 = (when declared(
      enum_lv_obj_tree_walk_res_t):
    when ownSizeof(enum_lv_obj_tree_walk_res_t) !=
        ownSizeof(enum_lv_obj_tree_walk_res_t_570426798):
      static :
        warning("Declaration of " & "enum_lv_obj_tree_walk_res_t" &
            " exists but with different size")
    enum_lv_obj_tree_walk_res_t
  else:
    enum_lv_obj_tree_walk_res_t_570426798)
  lv_checkbox_t_570426969 = (when declared(lv_checkbox_t):
    when ownSizeof(lv_checkbox_t) != ownSizeof(lv_checkbox_t_570426968):
      static :
        warning("Declaration of " & "lv_checkbox_t" &
            " exists but with different size")
    lv_checkbox_t
  else:
    lv_checkbox_t_570426968)
  lv_color16_t_570426509 = (when declared(lv_color16_t):
    when ownSizeof(lv_color16_t) != ownSizeof(lv_color16_t_570426508):
      static :
        warning("Declaration of " & "lv_color16_t" &
            " exists but with different size")
    lv_color16_t
  else:
    lv_color16_t_570426508)
  struct_lv_img_decoder_dsc_t_570426623 = (when declared(
      struct_lv_img_decoder_dsc_t):
    when ownSizeof(struct_lv_img_decoder_dsc_t) !=
        ownSizeof(struct_lv_img_decoder_dsc_t_570426622):
      static :
        warning("Declaration of " & "struct_lv_img_decoder_dsc_t" &
            " exists but with different size")
    struct_lv_img_decoder_dsc_t
  else:
    struct_lv_img_decoder_dsc_t_570426622)
  struct_lv_dropdown_list_t_570427015 = (when declared(struct_lv_dropdown_list_t):
    when ownSizeof(struct_lv_dropdown_list_t) !=
        ownSizeof(struct_lv_dropdown_list_t_570427014):
      static :
        warning("Declaration of " & "struct_lv_dropdown_list_t" &
            " exists but with different size")
    struct_lv_dropdown_list_t
  else:
    struct_lv_dropdown_list_t_570427014)
  lv_anim_custom_exec_cb_t_570426447 = (when declared(lv_anim_custom_exec_cb_t):
    when ownSizeof(lv_anim_custom_exec_cb_t) !=
        ownSizeof(lv_anim_custom_exec_cb_t_570426446):
      static :
        warning("Declaration of " & "lv_anim_custom_exec_cb_t" &
            " exists but with different size")
    lv_anim_custom_exec_cb_t
  else:
    lv_anim_custom_exec_cb_t_570426446)
  struct_lv_canvas_t_570427029 = (when declared(struct_lv_canvas_t):
    when ownSizeof(struct_lv_canvas_t) != ownSizeof(struct_lv_canvas_t_570427028):
      static :
        warning("Declaration of " & "struct_lv_canvas_t" &
            " exists but with different size")
    struct_lv_canvas_t
  else:
    struct_lv_canvas_t_570427028)
  struct_lv_gradient_cache_t_570426647 = (when declared(
      struct_lv_gradient_cache_t):
    when ownSizeof(struct_lv_gradient_cache_t) !=
        ownSizeof(struct_lv_gradient_cache_t_570426646):
      static :
        warning("Declaration of " & "struct_lv_gradient_cache_t" &
            " exists but with different size")
    struct_lv_gradient_cache_t
  else:
    struct_lv_gradient_cache_t_570426646)
  lv_anim_start_cb_t_570426451 = (when declared(lv_anim_start_cb_t):
    when ownSizeof(lv_anim_start_cb_t) != ownSizeof(lv_anim_start_cb_t_570426450):
      static :
        warning("Declaration of " & "lv_anim_start_cb_t" &
            " exists but with different size")
    lv_anim_start_cb_t
  else:
    lv_anim_start_cb_t_570426450)
  lv_draw_mask_t_570426733 = (when declared(lv_draw_mask_t):
    when ownSizeof(lv_draw_mask_t) != ownSizeof(lv_draw_mask_t_570426732):
      static :
        warning("Declaration of " & "lv_draw_mask_t" &
            " exists but with different size")
    lv_draw_mask_t
  else:
    lv_draw_mask_t_570426732)
  lv_fs_whence_t_570426597 = (when declared(lv_fs_whence_t):
    when ownSizeof(lv_fs_whence_t) != ownSizeof(lv_fs_whence_t_570426596):
      static :
        warning("Declaration of " & "lv_fs_whence_t" &
            " exists but with different size")
    lv_fs_whence_t
  else:
    lv_fs_whence_t_570426596)
  lv_state_t_570426789 = (when declared(lv_state_t):
    when ownSizeof(lv_state_t) != ownSizeof(lv_state_t_570426788):
      static :
        warning("Declaration of " & "lv_state_t" &
            " exists but with different size")
    lv_state_t
  else:
    lv_state_t_570426788)
  lv_font_fmt_txt_kern_classes_t_570426909 = (when declared(
      lv_font_fmt_txt_kern_classes_t):
    when ownSizeof(lv_font_fmt_txt_kern_classes_t) !=
        ownSizeof(lv_font_fmt_txt_kern_classes_t_570426908):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_kern_classes_t" &
            " exists but with different size")
    lv_font_fmt_txt_kern_classes_t
  else:
    lv_font_fmt_txt_kern_classes_t_570426908)
  lv_scr_load_anim_t_570426891 = (when declared(lv_scr_load_anim_t):
    when ownSizeof(lv_scr_load_anim_t) != ownSizeof(lv_scr_load_anim_t_570426890):
      static :
        warning("Declaration of " & "lv_scr_load_anim_t" &
            " exists but with different size")
    lv_scr_load_anim_t
  else:
    lv_scr_load_anim_t_570426890)
  lv_font_fmt_txt_cmap_t_570426901 = (when declared(lv_font_fmt_txt_cmap_t):
    when ownSizeof(lv_font_fmt_txt_cmap_t) != ownSizeof(lv_font_fmt_txt_cmap_t_570426900):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_cmap_t" &
            " exists but with different size")
    lv_font_fmt_txt_cmap_t
  else:
    lv_font_fmt_txt_cmap_t_570426900)
  struct_lv_bar_anim_t_570426977 = (when declared(struct_lv_bar_anim_t):
    when ownSizeof(struct_lv_bar_anim_t) != ownSizeof(struct_lv_bar_anim_t_570426976):
      static :
        warning("Declaration of " & "struct_lv_bar_anim_t" &
            " exists but with different size")
    struct_lv_bar_anim_t
  else:
    struct_lv_bar_anim_t_570426976)
  lv_scroll_snap_t_570426807 = (when declared(lv_scroll_snap_t):
    when ownSizeof(lv_scroll_snap_t) != ownSizeof(lv_scroll_snap_t_570426806):
      static :
        warning("Declaration of " & "lv_scroll_snap_t" &
            " exists but with different size")
    lv_scroll_snap_t
  else:
    lv_scroll_snap_t_570426806)
  lv_timer_cb_t_570426415 = (when declared(lv_timer_cb_t):
    when ownSizeof(lv_timer_cb_t) != ownSizeof(lv_timer_cb_t_570426414):
      static :
        warning("Declaration of " & "lv_timer_cb_t" &
            " exists but with different size")
    lv_timer_cb_t
  else:
    lv_timer_cb_t_570426414)
  lv_color32_t_570426513 = (when declared(lv_color32_t):
    when ownSizeof(lv_color32_t) != ownSizeof(lv_color32_t_570426512):
      static :
        warning("Declaration of " & "lv_color32_t" &
            " exists but with different size")
    lv_color32_t
  else:
    lv_color32_t_570426512)
  struct_lv_style_const_prop_t_570426573 = (when declared(
      struct_lv_style_const_prop_t):
    when ownSizeof(struct_lv_style_const_prop_t) !=
        ownSizeof(struct_lv_style_const_prop_t_570426572):
      static :
        warning("Declaration of " & "struct_lv_style_const_prop_t" &
            " exists but with different size")
    struct_lv_style_const_prop_t
  else:
    struct_lv_style_const_prop_t_570426572)
  lv_draw_layer_ctx_t_570426735 = (when declared(lv_draw_layer_ctx_t):
    when ownSizeof(lv_draw_layer_ctx_t) != ownSizeof(lv_draw_layer_ctx_t_570426734):
      static :
        warning("Declaration of " & "lv_draw_layer_ctx_t" &
            " exists but with different size")
    lv_draw_layer_ctx_t
  else:
    lv_draw_layer_ctx_t_570426734)
  lv_draw_mask_type_t_570426685 = (when declared(lv_draw_mask_type_t):
    when ownSizeof(lv_draw_mask_type_t) != ownSizeof(lv_draw_mask_type_t_570426684):
      static :
        warning("Declaration of " & "lv_draw_mask_type_t" &
            " exists but with different size")
    lv_draw_mask_type_t
  else:
    lv_draw_mask_type_t_570426684)
  lv_draw_mask_line_param_t_570426697 = (when declared(lv_draw_mask_line_param_t):
    when ownSizeof(lv_draw_mask_line_param_t) !=
        ownSizeof(lv_draw_mask_line_param_t_570426696):
      static :
        warning("Declaration of " & "lv_draw_mask_line_param_t" &
            " exists but with different size")
    lv_draw_mask_line_param_t
  else:
    lv_draw_mask_line_param_t_570426696)
  struct_lv_spinbox_t_570427139 = (when declared(struct_lv_spinbox_t):
    when ownSizeof(struct_lv_spinbox_t) != ownSizeof(struct_lv_spinbox_t_570427138):
      static :
        warning("Declaration of " & "struct_lv_spinbox_t" &
            " exists but with different size")
    struct_lv_spinbox_t
  else:
    struct_lv_spinbox_t_570427138)
  enum_lv_group_refocus_policy_t_570426875 = (when declared(
      enum_lv_group_refocus_policy_t):
    when ownSizeof(enum_lv_group_refocus_policy_t) !=
        ownSizeof(enum_lv_group_refocus_policy_t_570426874):
      static :
        warning("Declaration of " & "enum_lv_group_refocus_policy_t" &
            " exists but with different size")
    enum_lv_group_refocus_policy_t
  else:
    enum_lv_group_refocus_policy_t_570426874)
  lv_draw_mask_radius_param_t_570426711 = (when declared(
      lv_draw_mask_radius_param_t):
    when ownSizeof(lv_draw_mask_radius_param_t) !=
        ownSizeof(lv_draw_mask_radius_param_t_570426710):
      static :
        warning("Declaration of " & "lv_draw_mask_radius_param_t" &
            " exists but with different size")
    lv_draw_mask_radius_param_t
  else:
    lv_draw_mask_radius_param_t_570426710)
  lv_font_fmt_txt_glyph_dsc_t_570426895 = (when declared(
      lv_font_fmt_txt_glyph_dsc_t):
    when ownSizeof(lv_font_fmt_txt_glyph_dsc_t) !=
        ownSizeof(lv_font_fmt_txt_glyph_dsc_t_570426894):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_glyph_dsc_t" &
            " exists but with different size")
    lv_font_fmt_txt_glyph_dsc_t
  else:
    lv_font_fmt_txt_glyph_dsc_t_570426894)
  lv_draw_line_dsc_t_570426671 = (when declared(lv_draw_line_dsc_t):
    when ownSizeof(lv_draw_line_dsc_t) != ownSizeof(lv_draw_line_dsc_t_570426670):
      static :
        warning("Declaration of " & "lv_draw_line_dsc_t" &
            " exists but with different size")
    lv_draw_line_dsc_t
  else:
    lv_draw_line_dsc_t_570426670)
  lv_keyboard_t_570427095 = (when declared(lv_keyboard_t):
    when ownSizeof(lv_keyboard_t) != ownSizeof(lv_keyboard_t_570427094):
      static :
        warning("Declaration of " & "lv_keyboard_t" &
            " exists but with different size")
    lv_keyboard_t
  else:
    lv_keyboard_t_570427094)
  lv_img_src_t_570426615 = (when declared(lv_img_src_t):
    when ownSizeof(lv_img_src_t) != ownSizeof(lv_img_src_t_570426614):
      static :
        warning("Declaration of " & "lv_img_src_t" &
            " exists but with different size")
    lv_img_src_t
  else:
    lv_img_src_t_570426614)
  struct_lv_tabview_t_570427143 = (when declared(struct_lv_tabview_t):
    when ownSizeof(struct_lv_tabview_t) != ownSizeof(struct_lv_tabview_t_570427142):
      static :
        warning("Declaration of " & "struct_lv_tabview_t" &
            " exists but with different size")
    struct_lv_tabview_t
  else:
    struct_lv_tabview_t_570427142)
  lv_disp_drv_t_570426755 = (when declared(lv_disp_drv_t):
    when ownSizeof(lv_disp_drv_t) != ownSizeof(lv_disp_drv_t_570426754):
      static :
        warning("Declaration of " & "lv_disp_drv_t" &
            " exists but with different size")
    lv_disp_drv_t
  else:
    lv_disp_drv_t_570426754)
  struct_lv_draw_line_dsc_t_570426669 = (when declared(struct_lv_draw_line_dsc_t):
    when ownSizeof(struct_lv_draw_line_dsc_t) !=
        ownSizeof(struct_lv_draw_line_dsc_t_570426668):
      static :
        warning("Declaration of " & "struct_lv_draw_line_dsc_t" &
            " exists but with different size")
    struct_lv_draw_line_dsc_t
  else:
    struct_lv_draw_line_dsc_t_570426668)
  lv_obj_tree_walk_cb_t_570426803 = (when declared(lv_obj_tree_walk_cb_t):
    when ownSizeof(lv_obj_tree_walk_cb_t) != ownSizeof(lv_obj_tree_walk_cb_t_570426802):
      static :
        warning("Declaration of " & "lv_obj_tree_walk_cb_t" &
            " exists but with different size")
    lv_obj_tree_walk_cb_t
  else:
    lv_obj_tree_walk_cb_t_570426802)
  lv_obj_t_570426883 = (when declared(lv_obj_t):
    when ownSizeof(lv_obj_t) != ownSizeof(lv_obj_t_570426882):
      static :
        warning("Declaration of " & "lv_obj_t" &
            " exists but with different size")
    lv_obj_t
  else:
    lv_obj_t_570426882)
  lv_layer_type_t_570426829 = (when declared(lv_layer_type_t):
    when ownSizeof(lv_layer_type_t) != ownSizeof(lv_layer_type_t_570426828):
      static :
        warning("Declaration of " & "lv_layer_type_t" &
            " exists but with different size")
    lv_layer_type_t
  else:
    lv_layer_type_t_570426828)
  struct_lv_draw_label_dsc_t_570426657 = (when declared(
      struct_lv_draw_label_dsc_t):
    when ownSizeof(struct_lv_draw_label_dsc_t) !=
        ownSizeof(struct_lv_draw_label_dsc_t_570426656):
      static :
        warning("Declaration of " & "struct_lv_draw_label_dsc_t" &
            " exists but with different size")
    struct_lv_draw_label_dsc_t
  else:
    struct_lv_draw_label_dsc_t_570426656)
  struct_lv_ll_t_570426741 = (when declared(struct_lv_ll_t):
    when ownSizeof(struct_lv_ll_t) != ownSizeof(struct_lv_ll_t_570426740):
      static :
        warning("Declaration of " & "struct_lv_ll_t" &
            " exists but with different size")
    struct_lv_ll_t
  else:
    struct_lv_ll_t_570426740)
  lv_indev_type_t_570426765 = (when declared(lv_indev_type_t):
    when ownSizeof(lv_indev_type_t) != ownSizeof(lv_indev_type_t_570426764):
      static :
        warning("Declaration of " & "lv_indev_type_t" &
            " exists but with different size")
    lv_indev_type_t
  else:
    lv_indev_type_t_570426764)
  enum_lv_obj_class_editable_t_570426837 = (when declared(
      enum_lv_obj_class_editable_t):
    when ownSizeof(enum_lv_obj_class_editable_t) !=
        ownSizeof(enum_lv_obj_class_editable_t_570426836):
      static :
        warning("Declaration of " & "enum_lv_obj_class_editable_t" &
            " exists but with different size")
    enum_lv_obj_class_editable_t
  else:
    enum_lv_obj_class_editable_t_570426836)
  lv_mem_buf_arr_t_570426433 = (when declared(lv_mem_buf_arr_t):
    when ownSizeof(lv_mem_buf_arr_t) != ownSizeof(lv_mem_buf_arr_t_570426432):
      static :
        warning("Declaration of " & "lv_mem_buf_arr_t" &
            " exists but with different size")
    lv_mem_buf_arr_t
  else:
    lv_mem_buf_arr_t_570426432)
  lv_theme_apply_cb_t_570426885 = (when declared(lv_theme_apply_cb_t):
    when ownSizeof(lv_theme_apply_cb_t) != ownSizeof(lv_theme_apply_cb_t_570426884):
      static :
        warning("Declaration of " & "lv_theme_apply_cb_t" &
            " exists but with different size")
    lv_theme_apply_cb_t
  else:
    lv_theme_apply_cb_t_570426884)
  struct_lv_area_t_570426473 = (when declared(struct_lv_area_t):
    when ownSizeof(struct_lv_area_t) != ownSizeof(struct_lv_area_t_570426472):
      static :
        warning("Declaration of " & "struct_lv_area_t" &
            " exists but with different size")
    struct_lv_area_t
  else:
    struct_lv_area_t_570426472)
  lv_style_transition_dsc_t_570426571 = (when declared(lv_style_transition_dsc_t):
    when ownSizeof(lv_style_transition_dsc_t) !=
        ownSizeof(lv_style_transition_dsc_t_570426570):
      static :
        warning("Declaration of " & "lv_style_transition_dsc_t" &
            " exists but with different size")
    lv_style_transition_dsc_t
  else:
    lv_style_transition_dsc_t_570426570)
  lv_font_fmt_txt_dsc_t_570426921 = (when declared(lv_font_fmt_txt_dsc_t):
    when ownSizeof(lv_font_fmt_txt_dsc_t) != ownSizeof(lv_font_fmt_txt_dsc_t_570426920):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_dsc_t" &
            " exists but with different size")
    lv_font_fmt_txt_dsc_t
  else:
    lv_font_fmt_txt_dsc_t_570426920)
  lv_chart_axis_t_570427069 = (when declared(lv_chart_axis_t):
    when ownSizeof(lv_chart_axis_t) != ownSizeof(lv_chart_axis_t_570427068):
      static :
        warning("Declaration of " & "lv_chart_axis_t" &
            " exists but with different size")
    lv_chart_axis_t
  else:
    lv_chart_axis_t_570427068)
  lv_imgbtn_state_t_570427175 = (when declared(lv_imgbtn_state_t):
    when ownSizeof(lv_imgbtn_state_t) != ownSizeof(lv_imgbtn_state_t_570427174):
      static :
        warning("Declaration of " & "lv_imgbtn_state_t" &
            " exists but with different size")
    lv_imgbtn_state_t
  else:
    lv_imgbtn_state_t_570427174)
  lv_label_t_570426947 = (when declared(lv_label_t):
    when ownSizeof(lv_label_t) != ownSizeof(lv_label_t_570426946):
      static :
        warning("Declaration of " & "lv_label_t" &
            " exists but with different size")
    lv_label_t
  else:
    lv_label_t_570426946)
  lv_chart_series_t_570427073 = (when declared(lv_chart_series_t):
    when ownSizeof(lv_chart_series_t) != ownSizeof(lv_chart_series_t_570427072):
      static :
        warning("Declaration of " & "lv_chart_series_t" &
            " exists but with different size")
    lv_chart_series_t
  else:
    lv_chart_series_t_570427072)
  lv_disp_rot_t_570426751 = (when declared(lv_disp_rot_t):
    when ownSizeof(lv_disp_rot_t) != ownSizeof(lv_disp_rot_t_570426750):
      static :
        warning("Declaration of " & "lv_disp_rot_t" &
            " exists but with different size")
    lv_disp_rot_t
  else:
    lv_disp_rot_t_570426750)
  enum_lv_grid_align_t_570427045 = (when declared(enum_lv_grid_align_t):
    when ownSizeof(enum_lv_grid_align_t) != ownSizeof(enum_lv_grid_align_t_570427044):
      static :
        warning("Declaration of " & "enum_lv_grid_align_t" &
            " exists but with different size")
    enum_lv_grid_align_t
  else:
    enum_lv_grid_align_t_570427044)
  internal_lv_bar_anim_t_570426979 = (when declared(internal_lv_bar_anim_t):
    when ownSizeof(internal_lv_bar_anim_t) != ownSizeof(internal_lv_bar_anim_t_570426978):
      static :
        warning("Declaration of " & "internal_lv_bar_anim_t" &
            " exists but with different size")
    internal_lv_bar_anim_t
  else:
    internal_lv_bar_anim_t_570426978)
  struct_lv_timer_t_570426417 = (when declared(struct_lv_timer_t):
    when ownSizeof(struct_lv_timer_t) != ownSizeof(struct_lv_timer_t_570426416):
      static :
        warning("Declaration of " & "struct_lv_timer_t" &
            " exists but with different size")
    struct_lv_timer_t
  else:
    struct_lv_timer_t_570426416)
  lv_draw_mask_map_param_t_570426719 = (when declared(lv_draw_mask_map_param_t):
    when ownSizeof(lv_draw_mask_map_param_t) !=
        ownSizeof(lv_draw_mask_map_param_t_570426718):
      static :
        warning("Declaration of " & "lv_draw_mask_map_param_t" &
            " exists but with different size")
    lv_draw_mask_map_param_t
  else:
    lv_draw_mask_map_param_t_570426718)
  lv_draw_mask_polygon_param_t_570426723 = (when declared(
      lv_draw_mask_polygon_param_t):
    when ownSizeof(lv_draw_mask_polygon_param_t) !=
        ownSizeof(lv_draw_mask_polygon_param_t_570426722):
      static :
        warning("Declaration of " & "lv_draw_mask_polygon_param_t" &
            " exists but with different size")
    lv_draw_mask_polygon_param_t
  else:
    lv_draw_mask_polygon_param_t_570426722)
  lv_chart_update_mode_t_570427067 = (when declared(lv_chart_update_mode_t):
    when ownSizeof(lv_chart_update_mode_t) != ownSizeof(lv_chart_update_mode_t_570427066):
      static :
        warning("Declaration of " & "lv_chart_update_mode_t" &
            " exists but with different size")
    lv_chart_update_mode_t
  else:
    lv_chart_update_mode_t_570427066)
  lv_draw_mask_res_t_570426677 = (when declared(lv_draw_mask_res_t):
    when ownSizeof(lv_draw_mask_res_t) != ownSizeof(lv_draw_mask_res_t_570426676):
      static :
        warning("Declaration of " & "lv_draw_mask_res_t" &
            " exists but with different size")
    lv_draw_mask_res_t
  else:
    lv_draw_mask_res_t_570426676)
  struct_lv_img_t_570426937 = (when declared(struct_lv_img_t):
    when ownSizeof(struct_lv_img_t) != ownSizeof(struct_lv_img_t_570426936):
      static :
        warning("Declaration of " & "struct_lv_img_t" &
            " exists but with different size")
    struct_lv_img_t
  else:
    struct_lv_img_t_570426936)
  enum_lv_led_draw_part_type_t_570427169 = (when declared(
      enum_lv_led_draw_part_type_t):
    when ownSizeof(enum_lv_led_draw_part_type_t) !=
        ownSizeof(enum_lv_led_draw_part_type_t_570427168):
      static :
        warning("Declaration of " & "enum_lv_led_draw_part_type_t" &
            " exists but with different size")
    enum_lv_led_draw_part_type_t
  else:
    enum_lv_led_draw_part_type_t_570427168)
  struct_lv_chart_tick_dsc_t_570427079 = (when declared(
      struct_lv_chart_tick_dsc_t):
    when ownSizeof(struct_lv_chart_tick_dsc_t) !=
        ownSizeof(struct_lv_chart_tick_dsc_t_570427078):
      static :
        warning("Declaration of " & "struct_lv_chart_tick_dsc_t" &
            " exists but with different size")
    struct_lv_chart_tick_dsc_t
  else:
    struct_lv_chart_tick_dsc_t_570427078)
  lv_img_cf_t_570426581 = (when declared(lv_img_cf_t):
    when ownSizeof(lv_img_cf_t) != ownSizeof(lv_img_cf_t_570426580):
      static :
        warning("Declaration of " & "lv_img_cf_t" &
            " exists but with different size")
    lv_img_cf_t
  else:
    lv_img_cf_t_570426580)
  lv_img_dsc_t_570426589 = (when declared(lv_img_dsc_t):
    when ownSizeof(lv_img_dsc_t) != ownSizeof(lv_img_dsc_t_570426588):
      static :
        warning("Declaration of " & "lv_img_dsc_t" &
            " exists but with different size")
    lv_img_dsc_t
  else:
    lv_img_dsc_t_570426588)
  lv_roller_mode_t_570427019 = (when declared(lv_roller_mode_t):
    when ownSizeof(lv_roller_mode_t) != ownSizeof(lv_roller_mode_t_570427018):
      static :
        warning("Declaration of " & "lv_roller_mode_t" &
            " exists but with different size")
    lv_roller_mode_t
  else:
    lv_roller_mode_t_570427018)
  internal_lv_draw_mask_common_dsc_t_570426693 = (when declared(
      internal_lv_draw_mask_common_dsc_t):
    when ownSizeof(internal_lv_draw_mask_common_dsc_t) !=
        ownSizeof(internal_lv_draw_mask_common_dsc_t_570426692):
      static :
        warning("Declaration of " & "internal_lv_draw_mask_common_dsc_t" &
            " exists but with different size")
    internal_lv_draw_mask_common_dsc_t
  else:
    internal_lv_draw_mask_common_dsc_t_570426692)
  enum_lv_anim_enable_t_570426437 = (when declared(enum_lv_anim_enable_t):
    when ownSizeof(enum_lv_anim_enable_t) != ownSizeof(enum_lv_anim_enable_t_570426436):
      static :
        warning("Declaration of " & "enum_lv_anim_enable_t" &
            " exists but with different size")
    enum_lv_anim_enable_t
  else:
    enum_lv_anim_enable_t_570426436)
  struct_lv_obj_draw_part_dsc_t_570426831 = (when declared(
      struct_lv_obj_draw_part_dsc_t):
    when ownSizeof(struct_lv_obj_draw_part_dsc_t) !=
        ownSizeof(struct_lv_obj_draw_part_dsc_t_570426830):
      static :
        warning("Declaration of " & "struct_lv_obj_draw_part_dsc_t" &
            " exists but with different size")
    struct_lv_obj_draw_part_dsc_t
  else:
    struct_lv_obj_draw_part_dsc_t_570426830)
  lv_draw_mask_xcb_t_570426687 = (when declared(lv_draw_mask_xcb_t):
    when ownSizeof(lv_draw_mask_xcb_t) != ownSizeof(lv_draw_mask_xcb_t_570426686):
      static :
        warning("Declaration of " & "lv_draw_mask_xcb_t" &
            " exists but with different size")
    lv_draw_mask_xcb_t
  else:
    lv_draw_mask_xcb_t_570426686)
  lv_imgbtn_t_570427179 = (when declared(lv_imgbtn_t):
    when ownSizeof(lv_imgbtn_t) != ownSizeof(lv_imgbtn_t_570427178):
      static :
        warning("Declaration of " & "lv_imgbtn_t" &
            " exists but with different size")
    lv_imgbtn_t
  else:
    lv_imgbtn_t_570427178)
  lv_layout_update_cb_t_570426637 = (when declared(lv_layout_update_cb_t):
    when ownSizeof(lv_layout_update_cb_t) != ownSizeof(lv_layout_update_cb_t_570426636):
      static :
        warning("Declaration of " & "lv_layout_update_cb_t" &
            " exists but with different size")
    lv_layout_update_cb_t
  else:
    lv_layout_update_cb_t_570426636)
  struct_lv_draw_arc_dsc_t_570426673 = (when declared(struct_lv_draw_arc_dsc_t):
    when ownSizeof(struct_lv_draw_arc_dsc_t) !=
        ownSizeof(struct_lv_draw_arc_dsc_t_570426672):
      static :
        warning("Declaration of " & "struct_lv_draw_arc_dsc_t" &
            " exists but with different size")
    struct_lv_draw_arc_dsc_t
  else:
    struct_lv_draw_arc_dsc_t_570426672)
  lv_ll_node_t_570426739 = (when declared(lv_ll_node_t):
    when ownSizeof(lv_ll_node_t) != ownSizeof(lv_ll_node_t_570426738):
      static :
        warning("Declaration of " & "lv_ll_node_t" &
            " exists but with different size")
    lv_ll_node_t
  else:
    lv_ll_node_t_570426738)
  lv_color1_t_570426501 = (when declared(lv_color1_t):
    when ownSizeof(lv_color1_t) != ownSizeof(lv_color1_t_570426500):
      static :
        warning("Declaration of " & "lv_color1_t" &
            " exists but with different size")
    lv_color1_t
  else:
    lv_color1_t_570426500)
  lv_part_t_570426791 = (when declared(lv_part_t):
    when ownSizeof(lv_part_t) != ownSizeof(lv_part_t_570426790):
      static :
        warning("Declaration of " & "lv_part_t" &
            " exists but with different size")
    lv_part_t
  else:
    lv_part_t_570426790)
  struct_lv_line_t_570426949 = (when declared(struct_lv_line_t):
    when ownSizeof(struct_lv_line_t) != ownSizeof(struct_lv_line_t_570426948):
      static :
        warning("Declaration of " & "struct_lv_line_t" &
            " exists but with different size")
    struct_lv_line_t
  else:
    struct_lv_line_t_570426948)
  lv_animimg_t_570427053 = (when declared(lv_animimg_t):
    when ownSizeof(lv_animimg_t) != ownSizeof(lv_animimg_t_570427052):
      static :
        warning("Declaration of " & "lv_animimg_t" &
            " exists but with different size")
    lv_animimg_t
  else:
    lv_animimg_t_570427052)
  lv_tabview_t_570427145 = (when declared(lv_tabview_t):
    when ownSizeof(lv_tabview_t) != ownSizeof(lv_tabview_t_570427144):
      static :
        warning("Declaration of " & "lv_tabview_t" &
            " exists but with different size")
    lv_tabview_t
  else:
    lv_tabview_t_570427144)
  internal_lv_draw_mask_radius_circle_dsc_t_570426705 = (when declared(
      internal_lv_draw_mask_radius_circle_dsc_t):
    when ownSizeof(internal_lv_draw_mask_radius_circle_dsc_t) !=
        ownSizeof(internal_lv_draw_mask_radius_circle_dsc_t_570426704):
      static :
        warning("Declaration of " & "internal_lv_draw_mask_radius_circle_dsc_t" &
            " exists but with different size")
    internal_lv_draw_mask_radius_circle_dsc_t
  else:
    internal_lv_draw_mask_radius_circle_dsc_t_570426704)
  enum_lv_disp_rot_t_570426749 = (when declared(enum_lv_disp_rot_t):
    when ownSizeof(enum_lv_disp_rot_t) != ownSizeof(enum_lv_disp_rot_t_570426748):
      static :
        warning("Declaration of " & "enum_lv_disp_rot_t" &
            " exists but with different size")
    enum_lv_disp_rot_t
  else:
    enum_lv_disp_rot_t_570426748)
  struct_lv_font_fmt_txt_dsc_t_570426919 = (when declared(
      struct_lv_font_fmt_txt_dsc_t):
    when ownSizeof(struct_lv_font_fmt_txt_dsc_t) !=
        ownSizeof(struct_lv_font_fmt_txt_dsc_t_570426918):
      static :
        warning("Declaration of " & "struct_lv_font_fmt_txt_dsc_t" &
            " exists but with different size")
    struct_lv_font_fmt_txt_dsc_t
  else:
    struct_lv_font_fmt_txt_dsc_t_570426918)
  lv_img_header_t_570426585 = (when declared(lv_img_header_t):
    when ownSizeof(lv_img_header_t) != ownSizeof(lv_img_header_t_570426584):
      static :
        warning("Declaration of " & "lv_img_header_t" &
            " exists but with different size")
    lv_img_header_t
  else:
    lv_img_header_t_570426584)
  lv_draw_layer_flags_t_570426727 = (when declared(lv_draw_layer_flags_t):
    when ownSizeof(lv_draw_layer_flags_t) != ownSizeof(lv_draw_layer_flags_t_570426726):
      static :
        warning("Declaration of " & "lv_draw_layer_flags_t" &
            " exists but with different size")
    lv_draw_layer_flags_t
  else:
    lv_draw_layer_flags_t_570426726)
  struct_lv_win_t_570427155 = (when declared(struct_lv_win_t):
    when ownSizeof(struct_lv_win_t) != ownSizeof(struct_lv_win_t_570427154):
      static :
        warning("Declaration of " & "struct_lv_win_t" &
            " exists but with different size")
    struct_lv_win_t
  else:
    struct_lv_win_t_570427154)
  internal_keep_pedantic_happy_570427049 = (when declared(
      internal_keep_pedantic_happy):
    when ownSizeof(internal_keep_pedantic_happy) !=
        ownSizeof(internal_keep_pedantic_happy_570427048):
      static :
        warning("Declaration of " & "internal_keep_pedantic_happy" &
            " exists but with different size")
    internal_keep_pedantic_happy
  else:
    internal_keep_pedantic_happy_570427048)
  lv_led_draw_part_type_t_570427171 = (when declared(lv_led_draw_part_type_t):
    when ownSizeof(lv_led_draw_part_type_t) !=
        ownSizeof(lv_led_draw_part_type_t_570427170):
      static :
        warning("Declaration of " & "lv_led_draw_part_type_t" &
            " exists but with different size")
    lv_led_draw_part_type_t
  else:
    lv_led_draw_part_type_t_570427170)
  struct_lv_img_cache_entry_t_570426633 = (when declared(
      struct_lv_img_cache_entry_t):
    when ownSizeof(struct_lv_img_cache_entry_t) !=
        ownSizeof(struct_lv_img_cache_entry_t_570426632):
      static :
        warning("Declaration of " & "struct_lv_img_cache_entry_t" &
            " exists but with different size")
    struct_lv_img_cache_entry_t
  else:
    struct_lv_img_cache_entry_t_570426632)
  struct_lv_btn_t_570426933 = (when declared(struct_lv_btn_t):
    when ownSizeof(struct_lv_btn_t) != ownSizeof(struct_lv_btn_t_570426932):
      static :
        warning("Declaration of " & "struct_lv_btn_t" &
            " exists but with different size")
    struct_lv_btn_t
  else:
    struct_lv_btn_t_570426932)
  lv_menu_history_t_570427107 = (when declared(lv_menu_history_t):
    when ownSizeof(lv_menu_history_t) != ownSizeof(lv_menu_history_t_570427106):
      static :
        warning("Declaration of " & "lv_menu_history_t" &
            " exists but with different size")
    lv_menu_history_t
  else:
    lv_menu_history_t_570427106)
  lv_uintptr_t_570426409 = (when declared(lv_uintptr_t):
    when ownSizeof(lv_uintptr_t) != ownSizeof(lv_uintptr_t_570426408):
      static :
        warning("Declaration of " & "lv_uintptr_t" &
            " exists but with different size")
    lv_uintptr_t
  else:
    lv_uintptr_t_570426408)
  struct_lv_chart_cursor_t_570427075 = (when declared(struct_lv_chart_cursor_t):
    when ownSizeof(struct_lv_chart_cursor_t) !=
        ownSizeof(struct_lv_chart_cursor_t_570427074):
      static :
        warning("Declaration of " & "struct_lv_chart_cursor_t" &
            " exists but with different size")
    struct_lv_chart_cursor_t
  else:
    struct_lv_chart_cursor_t_570427074)
  lv_obj_class_group_def_t_570426843 = (when declared(lv_obj_class_group_def_t):
    when ownSizeof(lv_obj_class_group_def_t) !=
        ownSizeof(lv_obj_class_group_def_t_570426842):
      static :
        warning("Declaration of " & "lv_obj_class_group_def_t" &
            " exists but with different size")
    lv_obj_class_group_def_t
  else:
    lv_obj_class_group_def_t_570426842)
  struct_lv_obj_style_t_570426815 = (when declared(struct_lv_obj_style_t):
    when ownSizeof(struct_lv_obj_style_t) != ownSizeof(struct_lv_obj_style_t_570426814):
      static :
        warning("Declaration of " & "struct_lv_obj_style_t" &
            " exists but with different size")
    struct_lv_obj_style_t
  else:
    struct_lv_obj_style_t_570426814)
  lv_event_code_t_570426853 = (when declared(lv_event_code_t):
    when ownSizeof(lv_event_code_t) != ownSizeof(lv_event_code_t_570426852):
      static :
        warning("Declaration of " & "lv_event_code_t" &
            " exists but with different size")
    lv_event_code_t
  else:
    lv_event_code_t_570426852)
  enum_lv_palette_t_570426529 = (when declared(enum_lv_palette_t):
    when ownSizeof(enum_lv_palette_t) != ownSizeof(enum_lv_palette_t_570426528):
      static :
        warning("Declaration of " & "enum_lv_palette_t" &
            " exists but with different size")
    enum_lv_palette_t
  else:
    enum_lv_palette_t_570426528)
  lv_draw_rect_dsc_t_570426653 = (when declared(lv_draw_rect_dsc_t):
    when ownSizeof(lv_draw_rect_dsc_t) != ownSizeof(lv_draw_rect_dsc_t_570426652):
      static :
        warning("Declaration of " & "lv_draw_rect_dsc_t" &
            " exists but with different size")
    lv_draw_rect_dsc_t
  else:
    lv_draw_rect_dsc_t_570426652)
  internal_lv_obj_style_t_570426817 = (when declared(internal_lv_obj_style_t):
    when ownSizeof(internal_lv_obj_style_t) !=
        ownSizeof(internal_lv_obj_style_t_570426816):
      static :
        warning("Declaration of " & "internal_lv_obj_style_t" &
            " exists but with different size")
    internal_lv_obj_style_t
  else:
    internal_lv_obj_style_t_570426816)
  struct_lv_calendar_date_t_570427057 = (when declared(struct_lv_calendar_date_t):
    when ownSizeof(struct_lv_calendar_date_t) !=
        ownSizeof(struct_lv_calendar_date_t_570427056):
      static :
        warning("Declaration of " & "struct_lv_calendar_date_t" &
            " exists but with different size")
    struct_lv_calendar_date_t
  else:
    struct_lv_calendar_date_t_570427056)
  lv_anim_path_cb_t_570426441 = (when declared(lv_anim_path_cb_t):
    when ownSizeof(lv_anim_path_cb_t) != ownSizeof(lv_anim_path_cb_t_570426440):
      static :
        warning("Declaration of " & "lv_anim_path_cb_t" &
            " exists but with different size")
    lv_anim_path_cb_t
  else:
    lv_anim_path_cb_t_570426440)
  lv_area_t_570426475 = (when declared(lv_area_t):
    when ownSizeof(lv_area_t) != ownSizeof(lv_area_t_570426474):
      static :
        warning("Declaration of " & "lv_area_t" &
            " exists but with different size")
    lv_area_t
  else:
    lv_area_t_570426474)
  internal_lv_obj_spec_attr_t_570426881 = (when declared(
      internal_lv_obj_spec_attr_t):
    when ownSizeof(internal_lv_obj_spec_attr_t) !=
        ownSizeof(internal_lv_obj_spec_attr_t_570426880):
      static :
        warning("Declaration of " & "internal_lv_obj_spec_attr_t" &
            " exists but with different size")
    internal_lv_obj_spec_attr_t
  else:
    internal_lv_obj_spec_attr_t_570426880)
  lv_obj_class_event_cb_t_570426845 = (when declared(lv_obj_class_event_cb_t):
    when ownSizeof(lv_obj_class_event_cb_t) !=
        ownSizeof(lv_obj_class_event_cb_t_570426844):
      static :
        warning("Declaration of " & "lv_obj_class_event_cb_t" &
            " exists but with different size")
    lv_obj_class_event_cb_t
  else:
    lv_obj_class_event_cb_t_570426844)
  internal_lv_draw_mask_saved_t_570426681 = (when declared(
      internal_lv_draw_mask_saved_t):
    when ownSizeof(internal_lv_draw_mask_saved_t) !=
        ownSizeof(internal_lv_draw_mask_saved_t_570426680):
      static :
        warning("Declaration of " & "internal_lv_draw_mask_saved_t" &
            " exists but with different size")
    internal_lv_draw_mask_saved_t
  else:
    internal_lv_draw_mask_saved_t_570426680)
  struct_lv_layout_dsc_t_570426641 = (when declared(struct_lv_layout_dsc_t):
    when ownSizeof(struct_lv_layout_dsc_t) != ownSizeof(struct_lv_layout_dsc_t_570426640):
      static :
        warning("Declaration of " & "struct_lv_layout_dsc_t" &
            " exists but with different size")
    struct_lv_layout_dsc_t
  else:
    struct_lv_layout_dsc_t_570426640)
  lv_text_cmd_state_t_570426535 = (when declared(lv_text_cmd_state_t):
    when ownSizeof(lv_text_cmd_state_t) != ownSizeof(lv_text_cmd_state_t_570426534):
      static :
        warning("Declaration of " & "lv_text_cmd_state_t" &
            " exists but with different size")
    lv_text_cmd_state_t
  else:
    lv_text_cmd_state_t_570426534)
  enum_lv_font_fmt_txt_bitmap_format_t_570426911 = (when declared(
      enum_lv_font_fmt_txt_bitmap_format_t):
    when ownSizeof(enum_lv_font_fmt_txt_bitmap_format_t) !=
        ownSizeof(enum_lv_font_fmt_txt_bitmap_format_t_570426910):
      static :
        warning("Declaration of " & "enum_lv_font_fmt_txt_bitmap_format_t" &
            " exists but with different size")
    enum_lv_font_fmt_txt_bitmap_format_t
  else:
    enum_lv_font_fmt_txt_bitmap_format_t_570426910)
  uintptr_t_570426411 = (when declared(uintptr_t):
    when ownSizeof(uintptr_t) != ownSizeof(uintptr_t_570426410):
      static :
        warning("Declaration of " & "uintptr_t" &
            " exists but with different size")
    uintptr_t
  else:
    uintptr_t_570426410)
  lv_color_hsv_t_570426519 = (when declared(lv_color_hsv_t):
    when ownSizeof(lv_color_hsv_t) != ownSizeof(lv_color_hsv_t_570426518):
      static :
        warning("Declaration of " & "lv_color_hsv_t" &
            " exists but with different size")
    lv_color_hsv_t
  else:
    lv_color_hsv_t_570426518)
  enum_lv_chart_draw_part_type_t_570427087 = (when declared(
      enum_lv_chart_draw_part_type_t):
    when ownSizeof(enum_lv_chart_draw_part_type_t) !=
        ownSizeof(enum_lv_chart_draw_part_type_t_570427086):
      static :
        warning("Declaration of " & "enum_lv_chart_draw_part_type_t" &
            " exists but with different size")
    enum_lv_chart_draw_part_type_t
  else:
    enum_lv_chart_draw_part_type_t_570427086)
  lv_arc_mode_t_570426923 = (when declared(lv_arc_mode_t):
    when ownSizeof(lv_arc_mode_t) != ownSizeof(lv_arc_mode_t_570426922):
      static :
        warning("Declaration of " & "lv_arc_mode_t" &
            " exists but with different size")
    lv_arc_mode_t
  else:
    lv_arc_mode_t_570426922)
  lv_font_fmt_txt_kern_pair_t_570426905 = (when declared(
      lv_font_fmt_txt_kern_pair_t):
    when ownSizeof(lv_font_fmt_txt_kern_pair_t) !=
        ownSizeof(lv_font_fmt_txt_kern_pair_t_570426904):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_kern_pair_t" &
            " exists but with different size")
    lv_font_fmt_txt_kern_pair_t
  else:
    lv_font_fmt_txt_kern_pair_t_570426904)
  lv_disp_draw_buf_t_570426747 = (when declared(lv_disp_draw_buf_t):
    when ownSizeof(lv_disp_draw_buf_t) != ownSizeof(lv_disp_draw_buf_t_570426746):
      static :
        warning("Declaration of " & "lv_disp_draw_buf_t" &
            " exists but with different size")
    lv_disp_draw_buf_t
  else:
    lv_disp_draw_buf_t_570426746)
  lv_draw_mask_fade_param_t_570426715 = (when declared(lv_draw_mask_fade_param_t):
    when ownSizeof(lv_draw_mask_fade_param_t) !=
        ownSizeof(lv_draw_mask_fade_param_t_570426714):
      static :
        warning("Declaration of " & "lv_draw_mask_fade_param_t" &
            " exists but with different size")
    lv_draw_mask_fade_param_t
  else:
    lv_draw_mask_fade_param_t_570426714)
  struct_lv_theme_t_570426759 = (when declared(struct_lv_theme_t):
    when ownSizeof(struct_lv_theme_t) != ownSizeof(struct_lv_theme_t_570426758):
      static :
        warning("Declaration of " & "struct_lv_theme_t" &
            " exists but with different size")
    struct_lv_theme_t
  else:
    struct_lv_theme_t_570426758)
  lv_table_cell_ctrl_t_570426953 = (when declared(lv_table_cell_ctrl_t):
    when ownSizeof(lv_table_cell_ctrl_t) != ownSizeof(lv_table_cell_ctrl_t_570426952):
      static :
        warning("Declaration of " & "lv_table_cell_ctrl_t" &
            " exists but with different size")
    lv_table_cell_ctrl_t
  else:
    lv_table_cell_ctrl_t_570426952)
  lv_event_t_570426855 = (when declared(lv_event_t):
    when ownSizeof(lv_event_t) != ownSizeof(lv_event_t_570426854):
      static :
        warning("Declaration of " & "lv_event_t" &
            " exists but with different size")
    lv_event_t
  else:
    lv_event_t_570426854)
  struct_lv_draw_mask_radius_param_t_570426709 = (when declared(
      struct_lv_draw_mask_radius_param_t):
    when ownSizeof(struct_lv_draw_mask_radius_param_t) !=
        ownSizeof(struct_lv_draw_mask_radius_param_t_570426708):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_radius_param_t" &
            " exists but with different size")
    struct_lv_draw_mask_radius_param_t
  else:
    struct_lv_draw_mask_radius_param_t_570426708)
  lv_group_focus_cb_t_570426869 = (when declared(lv_group_focus_cb_t):
    when ownSizeof(lv_group_focus_cb_t) != ownSizeof(lv_group_focus_cb_t_570426868):
      static :
        warning("Declaration of " & "lv_group_focus_cb_t" &
            " exists but with different size")
    lv_group_focus_cb_t
  else:
    lv_group_focus_cb_t_570426868)
  lv_group_edge_cb_t_570426871 = (when declared(lv_group_edge_cb_t):
    when ownSizeof(lv_group_edge_cb_t) != ownSizeof(lv_group_edge_cb_t_570426870):
      static :
        warning("Declaration of " & "lv_group_edge_cb_t" &
            " exists but with different size")
    lv_group_edge_cb_t
  else:
    lv_group_edge_cb_t_570426870)
  struct_lv_chart_series_t_570427071 = (when declared(struct_lv_chart_series_t):
    when ownSizeof(struct_lv_chart_series_t) !=
        ownSizeof(struct_lv_chart_series_t_570427070):
      static :
        warning("Declaration of " & "struct_lv_chart_series_t" &
            " exists but with different size")
    struct_lv_chart_series_t
  else:
    struct_lv_chart_series_t_570427070)
  lv_cover_check_info_t_570426865 = (when declared(lv_cover_check_info_t):
    when ownSizeof(lv_cover_check_info_t) != ownSizeof(lv_cover_check_info_t_570426864):
      static :
        warning("Declaration of " & "lv_cover_check_info_t" &
            " exists but with different size")
    lv_cover_check_info_t
  else:
    lv_cover_check_info_t_570426864)
  struct_lv_menu_t_570427109 = (when declared(struct_lv_menu_t):
    when ownSizeof(struct_lv_menu_t) != ownSizeof(struct_lv_menu_t_570427108):
      static :
        warning("Declaration of " & "struct_lv_menu_t" &
            " exists but with different size")
    struct_lv_menu_t
  else:
    struct_lv_menu_t_570427108)
  lv_bar_t_570426983 = (when declared(lv_bar_t):
    when ownSizeof(lv_bar_t) != ownSizeof(lv_bar_t_570426982):
      static :
        warning("Declaration of " & "lv_bar_t" &
            " exists but with different size")
    lv_bar_t
  else:
    lv_bar_t_570426982)
  lv_grad_color_t_570426645 = (when declared(lv_grad_color_t):
    when ownSizeof(lv_grad_color_t) != ownSizeof(lv_grad_color_t_570426644):
      static :
        warning("Declaration of " & "lv_grad_color_t" &
            " exists but with different size")
    lv_grad_color_t
  else:
    lv_grad_color_t_570426644)
  lv_btnmatrix_t_570427005 = (when declared(lv_btnmatrix_t):
    when ownSizeof(lv_btnmatrix_t) != ownSizeof(lv_btnmatrix_t_570427004):
      static :
        warning("Declaration of " & "lv_btnmatrix_t" &
            " exists but with different size")
    lv_btnmatrix_t
  else:
    lv_btnmatrix_t_570427004)
  lv_opa_t_570426521 = (when declared(lv_opa_t):
    when ownSizeof(lv_opa_t) != ownSizeof(lv_opa_t_570426520):
      static :
        warning("Declaration of " & "lv_opa_t" &
            " exists but with different size")
    lv_opa_t
  else:
    lv_opa_t_570426520)
  internal_lv_style_state_cmp_t_570426811 = (when declared(
      internal_lv_style_state_cmp_t):
    when ownSizeof(internal_lv_style_state_cmp_t) !=
        ownSizeof(internal_lv_style_state_cmp_t_570426810):
      static :
        warning("Declaration of " & "internal_lv_style_state_cmp_t" &
            " exists but with different size")
    internal_lv_style_state_cmp_t
  else:
    internal_lv_style_state_cmp_t_570426810)
  enum_lv_style_prop_t_570426563 = (when declared(enum_lv_style_prop_t):
    when ownSizeof(enum_lv_style_prop_t) != ownSizeof(enum_lv_style_prop_t_570426562):
      static :
        warning("Declaration of " & "enum_lv_style_prop_t" &
            " exists but with different size")
    enum_lv_style_prop_t
  else:
    enum_lv_style_prop_t_570426562)
  lv_roller_t_570427023 = (when declared(lv_roller_t):
    when ownSizeof(lv_roller_t) != ownSizeof(lv_roller_t_570427022):
      static :
        warning("Declaration of " & "lv_roller_t" &
            " exists but with different size")
    lv_roller_t
  else:
    lv_roller_t_570427022)
  struct_lv_sqrt_res_t_570426421 = (when declared(struct_lv_sqrt_res_t):
    when ownSizeof(struct_lv_sqrt_res_t) != ownSizeof(struct_lv_sqrt_res_t_570426420):
      static :
        warning("Declaration of " & "struct_lv_sqrt_res_t" &
            " exists but with different size")
    struct_lv_sqrt_res_t
  else:
    struct_lv_sqrt_res_t_570426420)
  lv_chart_tick_dsc_t_570427081 = (when declared(lv_chart_tick_dsc_t):
    when ownSizeof(lv_chart_tick_dsc_t) != ownSizeof(lv_chart_tick_dsc_t_570427080):
      static :
        warning("Declaration of " & "lv_chart_tick_dsc_t" &
            " exists but with different size")
    lv_chart_tick_dsc_t
  else:
    lv_chart_tick_dsc_t_570427080)
  enum_lv_btnmatrix_draw_part_type_t_570427007 = (when declared(
      enum_lv_btnmatrix_draw_part_type_t):
    when ownSizeof(enum_lv_btnmatrix_draw_part_type_t) !=
        ownSizeof(enum_lv_btnmatrix_draw_part_type_t_570427006):
      static :
        warning("Declaration of " & "enum_lv_btnmatrix_draw_part_type_t" &
            " exists but with different size")
    enum_lv_btnmatrix_draw_part_type_t
  else:
    enum_lv_btnmatrix_draw_part_type_t_570427006)
  struct_lv_font_fmt_txt_kern_classes_t_570426907 = (when declared(
      struct_lv_font_fmt_txt_kern_classes_t):
    when ownSizeof(struct_lv_font_fmt_txt_kern_classes_t) !=
        ownSizeof(struct_lv_font_fmt_txt_kern_classes_t_570426906):
      static :
        warning("Declaration of " & "struct_lv_font_fmt_txt_kern_classes_t" &
            " exists but with different size")
    struct_lv_font_fmt_txt_kern_classes_t
  else:
    struct_lv_font_fmt_txt_kern_classes_t_570426906)
  struct_lv_disp_drv_t_570426753 = (when declared(struct_lv_disp_drv_t):
    when ownSizeof(struct_lv_disp_drv_t) != ownSizeof(struct_lv_disp_drv_t_570426752):
      static :
        warning("Declaration of " & "struct_lv_disp_drv_t" &
            " exists but with different size")
    struct_lv_disp_drv_t
  else:
    struct_lv_disp_drv_t_570426752)
  struct_lv_label_t_570426945 = (when declared(struct_lv_label_t):
    when ownSizeof(struct_lv_label_t) != ownSizeof(struct_lv_label_t_570426944):
      static :
        warning("Declaration of " & "struct_lv_label_t" &
            " exists but with different size")
    struct_lv_label_t
  else:
    struct_lv_label_t_570426944)
  lv_span_overflow_t_570427181 = (when declared(lv_span_overflow_t):
    when ownSizeof(lv_span_overflow_t) != ownSizeof(lv_span_overflow_t_570427180):
      static :
        warning("Declaration of " & "lv_span_overflow_t" &
            " exists but with different size")
    lv_span_overflow_t
  else:
    lv_span_overflow_t_570427180)
  struct_lv_fs_drv_t_570426599 = (when declared(struct_lv_fs_drv_t):
    when ownSizeof(struct_lv_fs_drv_t) != ownSizeof(struct_lv_fs_drv_t_570426598):
      static :
        warning("Declaration of " & "struct_lv_fs_drv_t" &
            " exists but with different size")
    struct_lv_fs_drv_t
  else:
    struct_lv_fs_drv_t_570426598)
  enum_lv_imgbtn_state_t_570427173 = (when declared(enum_lv_imgbtn_state_t):
    when ownSizeof(enum_lv_imgbtn_state_t) != ownSizeof(enum_lv_imgbtn_state_t_570427172):
      static :
        warning("Declaration of " & "enum_lv_imgbtn_state_t" &
            " exists but with different size")
    enum_lv_imgbtn_state_t
  else:
    enum_lv_imgbtn_state_t_570427172)
  lv_slider_draw_part_type_t_570426997 = (when declared(
      lv_slider_draw_part_type_t):
    when ownSizeof(lv_slider_draw_part_type_t) !=
        ownSizeof(lv_slider_draw_part_type_t_570426996):
      static :
        warning("Declaration of " & "lv_slider_draw_part_type_t" &
            " exists but with different size")
    lv_slider_draw_part_type_t
  else:
    lv_slider_draw_part_type_t_570426996)
  lv_switch_t_570427035 = (when declared(lv_switch_t):
    when ownSizeof(lv_switch_t) != ownSizeof(lv_switch_t_570427034):
      static :
        warning("Declaration of " & "lv_switch_t" &
            " exists but with different size")
    lv_switch_t
  else:
    lv_switch_t_570427034)
  struct_lv_imgbtn_t_570427177 = (when declared(struct_lv_imgbtn_t):
    when ownSizeof(struct_lv_imgbtn_t) != ownSizeof(struct_lv_imgbtn_t_570427176):
      static :
        warning("Declaration of " & "struct_lv_imgbtn_t" &
            " exists but with different size")
    struct_lv_imgbtn_t
  else:
    struct_lv_imgbtn_t_570427176)
  lv_indev_data_t_570426773 = (when declared(lv_indev_data_t):
    when ownSizeof(lv_indev_data_t) != ownSizeof(lv_indev_data_t_570426772):
      static :
        warning("Declaration of " & "lv_indev_data_t" &
            " exists but with different size")
    lv_indev_data_t
  else:
    lv_indev_data_t_570426772)
  struct_lv_meter_scale_t_570427121 = (when declared(struct_lv_meter_scale_t):
    when ownSizeof(struct_lv_meter_scale_t) !=
        ownSizeof(struct_lv_meter_scale_t_570427120):
      static :
        warning("Declaration of " & "struct_lv_meter_scale_t" &
            " exists but with different size")
    struct_lv_meter_scale_t
  else:
    struct_lv_meter_scale_t_570427120)
  struct_lv_obj_style_transition_dsc_t_570426819 = (when declared(
      struct_lv_obj_style_transition_dsc_t):
    when ownSizeof(struct_lv_obj_style_transition_dsc_t) !=
        ownSizeof(struct_lv_obj_style_transition_dsc_t_570426818):
      static :
        warning("Declaration of " & "struct_lv_obj_style_transition_dsc_t" &
            " exists but with different size")
    struct_lv_obj_style_transition_dsc_t
  else:
    struct_lv_obj_style_transition_dsc_t_570426818)
  lv_font_glyph_dsc_t_570426493 = (when declared(lv_font_glyph_dsc_t):
    when ownSizeof(lv_font_glyph_dsc_t) != ownSizeof(lv_font_glyph_dsc_t_570426492):
      static :
        warning("Declaration of " & "lv_font_glyph_dsc_t" &
            " exists but with different size")
    lv_font_glyph_dsc_t
  else:
    lv_font_glyph_dsc_t_570426492)
  lv_style_value_t_570426561 = (when declared(lv_style_value_t):
    when ownSizeof(lv_style_value_t) != ownSizeof(lv_style_value_t_570426560):
      static :
        warning("Declaration of " & "lv_style_value_t" &
            " exists but with different size")
    lv_style_value_t
  else:
    lv_style_value_t_570426560)
  internal_lv_draw_mask_radius_circle_dsc_arr_t_570426707 = (when declared(
      internal_lv_draw_mask_radius_circle_dsc_arr_t):
    when ownSizeof(internal_lv_draw_mask_radius_circle_dsc_arr_t) !=
        ownSizeof(internal_lv_draw_mask_radius_circle_dsc_arr_t_570426706):
      static :
        warning("Declaration of " &
            "internal_lv_draw_mask_radius_circle_dsc_arr_t" &
            " exists but with different size")
    internal_lv_draw_mask_radius_circle_dsc_arr_t
  else:
    internal_lv_draw_mask_radius_circle_dsc_arr_t_570426706)
  lv_draw_ctx_t_570426737 = (when declared(lv_draw_ctx_t):
    when ownSizeof(lv_draw_ctx_t) != ownSizeof(lv_draw_ctx_t_570426736):
      static :
        warning("Declaration of " & "lv_draw_ctx_t" &
            " exists but with different size")
    lv_draw_ctx_t
  else:
    lv_draw_ctx_t_570426736)
  lv_group_t_570426873 = (when declared(lv_group_t):
    when ownSizeof(lv_group_t) != ownSizeof(lv_group_t_570426872):
      static :
        warning("Declaration of " & "lv_group_t" &
            " exists but with different size")
    lv_group_t
  else:
    lv_group_t_570426872)
  struct_lv_meter_t_570427131 = (when declared(struct_lv_meter_t):
    when ownSizeof(struct_lv_meter_t) != ownSizeof(struct_lv_meter_t_570427130):
      static :
        warning("Declaration of " & "struct_lv_meter_t" &
            " exists but with different size")
    struct_lv_meter_t
  else:
    struct_lv_meter_t_570427130)
  struct_lv_indev_data_t_570426771 = (when declared(struct_lv_indev_data_t):
    when ownSizeof(struct_lv_indev_data_t) != ownSizeof(struct_lv_indev_data_t_570426770):
      static :
        warning("Declaration of " & "struct_lv_indev_data_t" &
            " exists but with different size")
    struct_lv_indev_data_t
  else:
    struct_lv_indev_data_t_570426770)
  lv_draw_mask_angle_param_t_570426701 = (when declared(
      lv_draw_mask_angle_param_t):
    when ownSizeof(lv_draw_mask_angle_param_t) !=
        ownSizeof(lv_draw_mask_angle_param_t_570426700):
      static :
        warning("Declaration of " & "lv_draw_mask_angle_param_t" &
            " exists but with different size")
    lv_draw_mask_angle_param_t
  else:
    lv_draw_mask_angle_param_t_570426700)
  lv_fs_drv_t_570426601 = (when declared(lv_fs_drv_t):
    when ownSizeof(lv_fs_drv_t) != ownSizeof(lv_fs_drv_t_570426600):
      static :
        warning("Declaration of " & "lv_fs_drv_t" &
            " exists but with different size")
    lv_fs_drv_t
  else:
    lv_fs_drv_t_570426600)
  enum_lv_draw_layer_flags_t_570426725 = (when declared(
      enum_lv_draw_layer_flags_t):
    when ownSizeof(enum_lv_draw_layer_flags_t) !=
        ownSizeof(enum_lv_draw_layer_flags_t_570426724):
      static :
        warning("Declaration of " & "enum_lv_draw_layer_flags_t" &
            " exists but with different size")
    enum_lv_draw_layer_flags_t
  else:
    enum_lv_draw_layer_flags_t_570426724)
  struct_lv_draw_img_dsc_t_570426665 = (when declared(struct_lv_draw_img_dsc_t):
    when ownSizeof(struct_lv_draw_img_dsc_t) !=
        ownSizeof(struct_lv_draw_img_dsc_t_570426664):
      static :
        warning("Declaration of " & "struct_lv_draw_img_dsc_t" &
            " exists but with different size")
    struct_lv_draw_img_dsc_t
  else:
    struct_lv_draw_img_dsc_t_570426664)
  struct_lv_style_t_570426577 = (when declared(struct_lv_style_t):
    when ownSizeof(struct_lv_style_t) != ownSizeof(struct_lv_style_t_570426576):
      static :
        warning("Declaration of " & "struct_lv_style_t" &
            " exists but with different size")
    struct_lv_style_t
  else:
    struct_lv_style_t_570426576)
  lv_point_t_570426471 = (when declared(lv_point_t):
    when ownSizeof(lv_point_t) != ownSizeof(lv_point_t_570426470):
      static :
        warning("Declaration of " & "lv_point_t" &
            " exists but with different size")
    lv_point_t
  else:
    lv_point_t_570426470)
  struct_lv_fs_file_cache_t_570426603 = (when declared(struct_lv_fs_file_cache_t):
    when ownSizeof(struct_lv_fs_file_cache_t) !=
        ownSizeof(struct_lv_fs_file_cache_t_570426602):
      static :
        warning("Declaration of " & "struct_lv_fs_file_cache_t" &
            " exists but with different size")
    struct_lv_fs_file_cache_t
  else:
    struct_lv_fs_file_cache_t_570426602)
  lv_fs_res_t_570426591 = (when declared(lv_fs_res_t):
    when ownSizeof(lv_fs_res_t) != ownSizeof(lv_fs_res_t_570426590):
      static :
        warning("Declaration of " & "lv_fs_res_t" &
            " exists but with different size")
    lv_fs_res_t
  else:
    lv_fs_res_t_570426590)
  enum_lv_arc_draw_part_type_t_570426929 = (when declared(
      enum_lv_arc_draw_part_type_t):
    when ownSizeof(enum_lv_arc_draw_part_type_t) !=
        ownSizeof(enum_lv_arc_draw_part_type_t_570426928):
      static :
        warning("Declaration of " & "enum_lv_arc_draw_part_type_t" &
            " exists but with different size")
    enum_lv_arc_draw_part_type_t
  else:
    enum_lv_arc_draw_part_type_t_570426928)
  lv_res_t_570426407 = (when declared(lv_res_t):
    when ownSizeof(lv_res_t) != ownSizeof(lv_res_t_570426406):
      static :
        warning("Declaration of " & "lv_res_t" &
            " exists but with different size")
    lv_res_t
  else:
    lv_res_t_570426406)
  lv_mem_buf_t_570426431 = (when declared(lv_mem_buf_t):
    when ownSizeof(lv_mem_buf_t) != ownSizeof(lv_mem_buf_t_570426430):
      static :
        warning("Declaration of " & "lv_mem_buf_t" &
            " exists but with different size")
    lv_mem_buf_t
  else:
    lv_mem_buf_t_570426430)
  struct_lv_gradient_stop_t_570426551 = (when declared(struct_lv_gradient_stop_t):
    when ownSizeof(struct_lv_gradient_stop_t) !=
        ownSizeof(struct_lv_gradient_stop_t_570426550):
      static :
        warning("Declaration of " & "struct_lv_gradient_stop_t" &
            " exists but with different size")
    struct_lv_gradient_stop_t
  else:
    struct_lv_gradient_stop_t_570426550)
  internal_lv_draw_mask_saved_arr_t_570426683 = (when declared(
      internal_lv_draw_mask_saved_arr_t):
    when ownSizeof(internal_lv_draw_mask_saved_arr_t) !=
        ownSizeof(internal_lv_draw_mask_saved_arr_t_570426682):
      static :
        warning("Declaration of " & "internal_lv_draw_mask_saved_arr_t" &
            " exists but with different size")
    internal_lv_draw_mask_saved_arr_t
  else:
    internal_lv_draw_mask_saved_arr_t_570426682)
  lv_indev_t_570426787 = (when declared(lv_indev_t):
    when ownSizeof(lv_indev_t) != ownSizeof(lv_indev_t_570426786):
      static :
        warning("Declaration of " & "lv_indev_t" &
            " exists but with different size")
    lv_indev_t
  else:
    lv_indev_t_570426786)
  lv_draw_label_dsc_t_570426659 = (when declared(lv_draw_label_dsc_t):
    when ownSizeof(lv_draw_label_dsc_t) != ownSizeof(lv_draw_label_dsc_t_570426658):
      static :
        warning("Declaration of " & "lv_draw_label_dsc_t" &
            " exists but with different size")
    lv_draw_label_dsc_t
  else:
    lv_draw_label_dsc_t_570426658)
  lv_anim_timeline_t_570426459 = (when declared(lv_anim_timeline_t):
    when ownSizeof(lv_anim_timeline_t) != ownSizeof(lv_anim_timeline_t_570426458):
      static :
        warning("Declaration of " & "lv_anim_timeline_t" &
            " exists but with different size")
    lv_anim_timeline_t
  else:
    lv_anim_timeline_t_570426458)
  struct_lv_fs_dir_t_570426611 = (when declared(struct_lv_fs_dir_t):
    when ownSizeof(struct_lv_fs_dir_t) != ownSizeof(struct_lv_fs_dir_t_570426610):
      static :
        warning("Declaration of " & "struct_lv_fs_dir_t" &
            " exists but with different size")
    struct_lv_fs_dir_t
  else:
    struct_lv_fs_dir_t_570426610)
  lv_draw_label_hint_t_570426663 = (when declared(lv_draw_label_hint_t):
    when ownSizeof(lv_draw_label_hint_t) != ownSizeof(lv_draw_label_hint_t_570426662):
      static :
        warning("Declaration of " & "lv_draw_label_hint_t" &
            " exists but with different size")
    lv_draw_label_hint_t
  else:
    lv_draw_label_hint_t_570426662)
  lv_font_fmt_txt_bitmap_format_t_570426913 = (when declared(
      lv_font_fmt_txt_bitmap_format_t):
    when ownSizeof(lv_font_fmt_txt_bitmap_format_t) !=
        ownSizeof(lv_font_fmt_txt_bitmap_format_t_570426912):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_bitmap_format_t" &
            " exists but with different size")
    lv_font_fmt_txt_bitmap_format_t
  else:
    lv_font_fmt_txt_bitmap_format_t_570426912)
  struct_lv_dropdown_t_570427011 = (when declared(struct_lv_dropdown_t):
    when ownSizeof(struct_lv_dropdown_t) != ownSizeof(struct_lv_dropdown_t_570427010):
      static :
        warning("Declaration of " & "struct_lv_dropdown_t" &
            " exists but with different size")
    struct_lv_dropdown_t
  else:
    struct_lv_dropdown_t_570427010)
  enum_lv_indev_state_t_570426767 = (when declared(enum_lv_indev_state_t):
    when ownSizeof(enum_lv_indev_state_t) != ownSizeof(enum_lv_indev_state_t_570426766):
      static :
        warning("Declaration of " & "enum_lv_indev_state_t" &
            " exists but with different size")
    enum_lv_indev_state_t
  else:
    enum_lv_indev_state_t_570426766)
  lv_vaformat_t_570426465 = (when declared(lv_vaformat_t):
    when ownSizeof(lv_vaformat_t) != ownSizeof(lv_vaformat_t_570426464):
      static :
        warning("Declaration of " & "lv_vaformat_t" &
            " exists but with different size")
    lv_vaformat_t
  else:
    lv_vaformat_t_570426464)
  struct_lv_indev_proc_t_570426779 = (when declared(struct_lv_indev_proc_t):
    when ownSizeof(struct_lv_indev_proc_t) != ownSizeof(struct_lv_indev_proc_t_570426778):
      static :
        warning("Declaration of " & "struct_lv_indev_proc_t" &
            " exists but with different size")
    struct_lv_indev_proc_t
  else:
    struct_lv_indev_proc_t_570426778)
  struct_lv_tileview_tile_t_570427151 = (when declared(struct_lv_tileview_tile_t):
    when ownSizeof(struct_lv_tileview_tile_t) !=
        ownSizeof(struct_lv_tileview_tile_t_570427150):
      static :
        warning("Declaration of " & "struct_lv_tileview_tile_t" &
            " exists but with different size")
    struct_lv_tileview_tile_t
  else:
    struct_lv_tileview_tile_t_570427150)
  lv_font_fmt_txt_cmap_type_t_570426897 = (when declared(
      lv_font_fmt_txt_cmap_type_t):
    when ownSizeof(lv_font_fmt_txt_cmap_type_t) !=
        ownSizeof(lv_font_fmt_txt_cmap_type_t_570426896):
      static :
        warning("Declaration of " & "lv_font_fmt_txt_cmap_type_t" &
            " exists but with different size")
    lv_font_fmt_txt_cmap_type_t
  else:
    lv_font_fmt_txt_cmap_type_t_570426896)
  struct_lv_draw_mask_line_param_t_570426695 = (when declared(
      struct_lv_draw_mask_line_param_t):
    when ownSizeof(struct_lv_draw_mask_line_param_t) !=
        ownSizeof(struct_lv_draw_mask_line_param_t_570426694):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_line_param_t" &
            " exists but with different size")
    struct_lv_draw_mask_line_param_t
  else:
    struct_lv_draw_mask_line_param_t_570426694)
  lv_flex_align_t_570427039 = (when declared(lv_flex_align_t):
    when ownSizeof(lv_flex_align_t) != ownSizeof(lv_flex_align_t_570427038):
      static :
        warning("Declaration of " & "lv_flex_align_t" &
            " exists but with different size")
    lv_flex_align_t
  else:
    lv_flex_align_t_570427038)
  struct_lv_menu_history_t_570427105 = (when declared(struct_lv_menu_history_t):
    when ownSizeof(struct_lv_menu_history_t) !=
        ownSizeof(struct_lv_menu_history_t_570427104):
      static :
        warning("Declaration of " & "struct_lv_menu_history_t" &
            " exists but with different size")
    struct_lv_menu_history_t
  else:
    struct_lv_menu_history_t_570427104)
  lv_font_t_570426497 = (when declared(lv_font_t):
    when ownSizeof(lv_font_t) != ownSizeof(lv_font_t_570426496):
      static :
        warning("Declaration of " & "lv_font_t" &
            " exists but with different size")
    lv_font_t
  else:
    lv_font_t_570426496)
  lv_checkbox_draw_part_type_t_570426973 = (when declared(
      lv_checkbox_draw_part_type_t):
    when ownSizeof(lv_checkbox_draw_part_type_t) !=
        ownSizeof(lv_checkbox_draw_part_type_t_570426972):
      static :
        warning("Declaration of " & "lv_checkbox_draw_part_type_t" &
            " exists but with different size")
    lv_checkbox_draw_part_type_t
  else:
    lv_checkbox_draw_part_type_t_570426972)
  lv_btnmatrix_btn_draw_cb_t_570427001 = (when declared(
      lv_btnmatrix_btn_draw_cb_t):
    when ownSizeof(lv_btnmatrix_btn_draw_cb_t) !=
        ownSizeof(lv_btnmatrix_btn_draw_cb_t_570427000):
      static :
        warning("Declaration of " & "lv_btnmatrix_btn_draw_cb_t" &
            " exists but with different size")
    lv_btnmatrix_btn_draw_cb_t
  else:
    lv_btnmatrix_btn_draw_cb_t_570427000)
  lv_base_dir_t_570426539 = (when declared(lv_base_dir_t):
    when ownSizeof(lv_base_dir_t) != ownSizeof(lv_base_dir_t_570426538):
      static :
        warning("Declaration of " & "lv_base_dir_t" &
            " exists but with different size")
    lv_base_dir_t
  else:
    lv_base_dir_t_570426538)
  lv_text_decor_t_570426543 = (when declared(lv_text_decor_t):
    when ownSizeof(lv_text_decor_t) != ownSizeof(lv_text_decor_t_570426542):
      static :
        warning("Declaration of " & "lv_text_decor_t" &
            " exists but with different size")
    lv_text_decor_t
  else:
    lv_text_decor_t_570426542)
  lv_img_decoder_open_f_t_570426621 = (when declared(lv_img_decoder_open_f_t):
    when ownSizeof(lv_img_decoder_open_f_t) !=
        ownSizeof(lv_img_decoder_open_f_t_570426620):
      static :
        warning("Declaration of " & "lv_img_decoder_open_f_t" &
            " exists but with different size")
    lv_img_decoder_open_f_t
  else:
    lv_img_decoder_open_f_t_570426620)
  lv_style_selector_t_570426813 = (when declared(lv_style_selector_t):
    when ownSizeof(lv_style_selector_t) != ownSizeof(lv_style_selector_t_570426812):
      static :
        warning("Declaration of " & "lv_style_selector_t" &
            " exists but with different size")
    lv_style_selector_t
  else:
    lv_style_selector_t_570426812)
  struct_lv_meter_indicator_t_570427127 = (when declared(
      struct_lv_meter_indicator_t):
    when ownSizeof(struct_lv_meter_indicator_t) !=
        ownSizeof(struct_lv_meter_indicator_t_570427126):
      static :
        warning("Declaration of " & "struct_lv_meter_indicator_t" &
            " exists but with different size")
    struct_lv_meter_indicator_t
  else:
    struct_lv_meter_indicator_t_570427126)
  enum_lv_indev_type_t_570426763 = (when declared(enum_lv_indev_type_t):
    when ownSizeof(enum_lv_indev_type_t) != ownSizeof(enum_lv_indev_type_t_570426762):
      static :
        warning("Declaration of " & "enum_lv_indev_type_t" &
            " exists but with different size")
    enum_lv_indev_type_t
  else:
    enum_lv_indev_type_t_570426762)
  struct_lv_draw_label_hint_t_570426661 = (when declared(
      struct_lv_draw_label_hint_t):
    when ownSizeof(struct_lv_draw_label_hint_t) !=
        ownSizeof(struct_lv_draw_label_hint_t_570426660):
      static :
        warning("Declaration of " & "struct_lv_draw_label_hint_t" &
            " exists but with different size")
    struct_lv_draw_label_hint_t
  else:
    struct_lv_draw_label_hint_t_570426660)
  struct_lv_obj_class_t_570426833 = (when declared(struct_lv_obj_class_t):
    when ownSizeof(struct_lv_obj_class_t) != ownSizeof(struct_lv_obj_class_t_570426832):
      static :
        warning("Declaration of " & "struct_lv_obj_class_t" &
            " exists but with different size")
    struct_lv_obj_class_t
  else:
    struct_lv_obj_class_t_570426832)
  lv_colorwheel_mode_t_570427159 = (when declared(lv_colorwheel_mode_t):
    when ownSizeof(lv_colorwheel_mode_t) != ownSizeof(lv_colorwheel_mode_t_570427158):
      static :
        warning("Declaration of " & "lv_colorwheel_mode_t" &
            " exists but with different size")
    lv_colorwheel_mode_t
  else:
    lv_colorwheel_mode_t_570427158)
  struct_lv_switch_t_570427033 = (when declared(struct_lv_switch_t):
    when ownSizeof(struct_lv_switch_t) != ownSizeof(struct_lv_switch_t_570427032):
      static :
        warning("Declaration of " & "struct_lv_switch_t" &
            " exists but with different size")
    struct_lv_switch_t
  else:
    struct_lv_switch_t_570427032)
  lv_chart_t_570427085 = (when declared(lv_chart_t):
    when ownSizeof(lv_chart_t) != ownSizeof(lv_chart_t_570427084):
      static :
        warning("Declaration of " & "lv_chart_t" &
            " exists but with different size")
    lv_chart_t
  else:
    lv_chart_t_570427084)
  lv_disp_t_570426761 = (when declared(lv_disp_t):
    when ownSizeof(lv_disp_t) != ownSizeof(lv_disp_t_570426760):
      static :
        warning("Declaration of " & "lv_disp_t" &
            " exists but with different size")
    lv_disp_t
  else:
    lv_disp_t_570426760)
  enum_lv_table_draw_part_type_t_570426963 = (when declared(
      enum_lv_table_draw_part_type_t):
    when ownSizeof(enum_lv_table_draw_part_type_t) !=
        ownSizeof(enum_lv_table_draw_part_type_t_570426962):
      static :
        warning("Declaration of " & "enum_lv_table_draw_part_type_t" &
            " exists but with different size")
    enum_lv_table_draw_part_type_t
  else:
    enum_lv_table_draw_part_type_t_570426962)
  lv_text_flag_t_570426533 = (when declared(lv_text_flag_t):
    when ownSizeof(lv_text_flag_t) != ownSizeof(lv_text_flag_t_570426532):
      static :
        warning("Declaration of " & "lv_text_flag_t" &
            " exists but with different size")
    lv_text_flag_t
  else:
    lv_text_flag_t_570426532)
  struct_lv_color_filter_dsc_t_570426525 = (when declared(
      struct_lv_color_filter_dsc_t):
    when ownSizeof(struct_lv_color_filter_dsc_t) !=
        ownSizeof(struct_lv_color_filter_dsc_t_570426524):
      static :
        warning("Declaration of " & "struct_lv_color_filter_dsc_t" &
            " exists but with different size")
    struct_lv_color_filter_dsc_t
  else:
    struct_lv_color_filter_dsc_t_570426524)
  struct_lv_group_t_570426785 = (when declared(struct_lv_group_t):
    when ownSizeof(struct_lv_group_t) != ownSizeof(struct_lv_group_t_570426784):
      static :
        warning("Declaration of " & "struct_lv_group_t" &
            " exists but with different size")
    struct_lv_group_t
  else:
    struct_lv_group_t_570426784)
  enum_lv_meter_draw_part_type_t_570427135 = (when declared(
      enum_lv_meter_draw_part_type_t):
    when ownSizeof(enum_lv_meter_draw_part_type_t) !=
        ownSizeof(enum_lv_meter_draw_part_type_t_570427134):
      static :
        warning("Declaration of " & "enum_lv_meter_draw_part_type_t" &
            " exists but with different size")
    enum_lv_meter_draw_part_type_t
  else:
    enum_lv_meter_draw_part_type_t_570427134)
  struct_lv_mem_monitor_t_570426425 = (when declared(struct_lv_mem_monitor_t):
    when ownSizeof(struct_lv_mem_monitor_t) !=
        ownSizeof(struct_lv_mem_monitor_t_570426424):
      static :
        warning("Declaration of " & "struct_lv_mem_monitor_t" &
            " exists but with different size")
    struct_lv_mem_monitor_t
  else:
    struct_lv_mem_monitor_t_570426424)
  lv_meter_draw_part_type_t_570427137 = (when declared(lv_meter_draw_part_type_t):
    when ownSizeof(lv_meter_draw_part_type_t) !=
        ownSizeof(lv_meter_draw_part_type_t_570427136):
      static :
        warning("Declaration of " & "lv_meter_draw_part_type_t" &
            " exists but with different size")
    lv_meter_draw_part_type_t
  else:
    lv_meter_draw_part_type_t_570427136)
  lv_canvas_t_570427031 = (when declared(lv_canvas_t):
    when ownSizeof(lv_canvas_t) != ownSizeof(lv_canvas_t_570427030):
      static :
        warning("Declaration of " & "lv_canvas_t" &
            " exists but with different size")
    lv_canvas_t
  else:
    lv_canvas_t_570427030)
  lv_dropdown_t_570427013 = (when declared(lv_dropdown_t):
    when ownSizeof(lv_dropdown_t) != ownSizeof(lv_dropdown_t_570427012):
      static :
        warning("Declaration of " & "lv_dropdown_t" &
            " exists but with different size")
    lv_dropdown_t
  else:
    lv_dropdown_t_570427012)
  enum_lv_obj_class_group_def_t_570426841 = (when declared(
      enum_lv_obj_class_group_def_t):
    when ownSizeof(enum_lv_obj_class_group_def_t) !=
        ownSizeof(enum_lv_obj_class_group_def_t_570426840):
      static :
        warning("Declaration of " & "enum_lv_obj_class_group_def_t" &
            " exists but with different size")
    enum_lv_obj_class_group_def_t
  else:
    enum_lv_obj_class_group_def_t_570426840)
  union_lv_color32_t_570426511 = (when declared(union_lv_color32_t):
    when ownSizeof(union_lv_color32_t) != ownSizeof(union_lv_color32_t_570426510):
      static :
        warning("Declaration of " & "union_lv_color32_t" &
            " exists but with different size")
    union_lv_color32_t
  else:
    union_lv_color32_t_570426510)
  lv_tileview_t_570427149 = (when declared(lv_tileview_t):
    when ownSizeof(lv_tileview_t) != ownSizeof(lv_tileview_t_570427148):
      static :
        warning("Declaration of " & "lv_tileview_t" &
            " exists but with different size")
    lv_tileview_t
  else:
    lv_tileview_t_570427148)
  lv_color_filter_dsc_t_570426527 = (when declared(lv_color_filter_dsc_t):
    when ownSizeof(lv_color_filter_dsc_t) != ownSizeof(lv_color_filter_dsc_t_570426526):
      static :
        warning("Declaration of " & "lv_color_filter_dsc_t" &
            " exists but with different size")
    lv_color_filter_dsc_t
  else:
    lv_color_filter_dsc_t_570426526)
  struct_lv_font_fmt_txt_kern_pair_t_570426903 = (when declared(
      struct_lv_font_fmt_txt_kern_pair_t):
    when ownSizeof(struct_lv_font_fmt_txt_kern_pair_t) !=
        ownSizeof(struct_lv_font_fmt_txt_kern_pair_t_570426902):
      static :
        warning("Declaration of " & "struct_lv_font_fmt_txt_kern_pair_t" &
            " exists but with different size")
    struct_lv_font_fmt_txt_kern_pair_t
  else:
    struct_lv_font_fmt_txt_kern_pair_t_570426902)
  struct_lv_draw_layer_ctx_t_570426729 = (when declared(
      struct_lv_draw_layer_ctx_t):
    when ownSizeof(struct_lv_draw_layer_ctx_t) !=
        ownSizeof(struct_lv_draw_layer_ctx_t_570426728):
      static :
        warning("Declaration of " & "struct_lv_draw_layer_ctx_t" &
            " exists but with different size")
    struct_lv_draw_layer_ctx_t
  else:
    struct_lv_draw_layer_ctx_t_570426728)
  va_list_570426463 = (when declared(va_list):
    when ownSizeof(va_list) != ownSizeof(va_list_570426462):
      static :
        warning("Declaration of " & "va_list" &
            " exists but with different size")
    va_list
  else:
    va_list_570426462)
  struct_lv_style_transition_dsc_t_570426569 = (when declared(
      struct_lv_style_transition_dsc_t):
    when ownSizeof(struct_lv_style_transition_dsc_t) !=
        ownSizeof(struct_lv_style_transition_dsc_t_570426568):
      static :
        warning("Declaration of " & "struct_lv_style_transition_dsc_t" &
            " exists but with different size")
    struct_lv_style_transition_dsc_t
  else:
    struct_lv_style_transition_dsc_t_570426568)
  struct_lv_roller_t_570427021 = (when declared(struct_lv_roller_t):
    when ownSizeof(struct_lv_roller_t) != ownSizeof(struct_lv_roller_t_570427020):
      static :
        warning("Declaration of " & "struct_lv_roller_t" &
            " exists but with different size")
    struct_lv_roller_t
  else:
    struct_lv_roller_t_570427020)
  lv_arc_draw_part_type_t_570426931 = (when declared(lv_arc_draw_part_type_t):
    when ownSizeof(lv_arc_draw_part_type_t) !=
        ownSizeof(lv_arc_draw_part_type_t_570426930):
      static :
        warning("Declaration of " & "lv_arc_draw_part_type_t" &
            " exists but with different size")
    lv_arc_draw_part_type_t
  else:
    lv_arc_draw_part_type_t_570426930)
  lv_spinbox_t_570427141 = (when declared(lv_spinbox_t):
    when ownSizeof(lv_spinbox_t) != ownSizeof(lv_spinbox_t_570427140):
      static :
        warning("Declaration of " & "lv_spinbox_t" &
            " exists but with different size")
    lv_spinbox_t
  else:
    lv_spinbox_t_570427140)
  lv_theme_t_570426887 = (when declared(lv_theme_t):
    when ownSizeof(lv_theme_t) != ownSizeof(lv_theme_t_570426886):
      static :
        warning("Declaration of " & "lv_theme_t" &
            " exists but with different size")
    lv_theme_t
  else:
    lv_theme_t_570426886)
  struct_lv_font_fmt_txt_cmap_t_570426899 = (when declared(
      struct_lv_font_fmt_txt_cmap_t):
    when ownSizeof(struct_lv_font_fmt_txt_cmap_t) !=
        ownSizeof(struct_lv_font_fmt_txt_cmap_t_570426898):
      static :
        warning("Declaration of " & "struct_lv_font_fmt_txt_cmap_t" &
            " exists but with different size")
    struct_lv_font_fmt_txt_cmap_t
  else:
    struct_lv_font_fmt_txt_cmap_t_570426898)
  struct_lv_draw_rect_dsc_t_570426651 = (when declared(struct_lv_draw_rect_dsc_t):
    when ownSizeof(struct_lv_draw_rect_dsc_t) !=
        ownSizeof(struct_lv_draw_rect_dsc_t_570426650):
      static :
        warning("Declaration of " & "struct_lv_draw_rect_dsc_t" &
            " exists but with different size")
    struct_lv_draw_rect_dsc_t
  else:
    struct_lv_draw_rect_dsc_t_570426650)
  struct_lv_bar_t_570426981 = (when declared(struct_lv_bar_t):
    when ownSizeof(struct_lv_bar_t) != ownSizeof(struct_lv_bar_t_570426980):
      static :
        warning("Declaration of " & "struct_lv_bar_t" &
            " exists but with different size")
    struct_lv_bar_t
  else:
    struct_lv_bar_t_570426980)
  lv_menu_mode_header_t_570427097 = (when declared(lv_menu_mode_header_t):
    when ownSizeof(lv_menu_mode_header_t) != ownSizeof(lv_menu_mode_header_t_570427096):
      static :
        warning("Declaration of " & "lv_menu_mode_header_t" &
            " exists but with different size")
    lv_menu_mode_header_t
  else:
    lv_menu_mode_header_t_570427096)
  struct_lv_img_dsc_t_570426587 = (when declared(struct_lv_img_dsc_t):
    when ownSizeof(struct_lv_img_dsc_t) != ownSizeof(struct_lv_img_dsc_t_570426586):
      static :
        warning("Declaration of " & "struct_lv_img_dsc_t" &
            " exists but with different size")
    struct_lv_img_dsc_t
  else:
    struct_lv_img_dsc_t_570426586)
  struct_lv_font_fmt_txt_glyph_dsc_t_570426893 = (when declared(
      struct_lv_font_fmt_txt_glyph_dsc_t):
    when ownSizeof(struct_lv_font_fmt_txt_glyph_dsc_t) !=
        ownSizeof(struct_lv_font_fmt_txt_glyph_dsc_t_570426892):
      static :
        warning("Declaration of " & "struct_lv_font_fmt_txt_glyph_dsc_t" &
            " exists but with different size")
    struct_lv_font_fmt_txt_glyph_dsc_t
  else:
    struct_lv_font_fmt_txt_glyph_dsc_t_570426892)
  struct_lv_slider_t_570426991 = (when declared(struct_lv_slider_t):
    when ownSizeof(struct_lv_slider_t) != ownSizeof(struct_lv_slider_t_570426990):
      static :
        warning("Declaration of " & "struct_lv_slider_t" &
            " exists but with different size")
    struct_lv_slider_t
  else:
    struct_lv_slider_t_570426990)
  lv_animimg_part_t_570427055 = (when declared(lv_animimg_part_t):
    when ownSizeof(lv_animimg_part_t) != ownSizeof(lv_animimg_part_t_570427054):
      static :
        warning("Declaration of " & "lv_animimg_part_t" &
            " exists but with different size")
    lv_animimg_part_t
  else:
    lv_animimg_part_t_570427054)
  lv_menu_t_570427111 = (when declared(lv_menu_t):
    when ownSizeof(lv_menu_t) != ownSizeof(lv_menu_t_570427110):
      static :
        warning("Declaration of " & "lv_menu_t" &
            " exists but with different size")
    lv_menu_t
  else:
    lv_menu_t_570427110)
  enum_lv_flex_flow_t_570427041 = (when declared(enum_lv_flex_flow_t):
    when ownSizeof(enum_lv_flex_flow_t) != ownSizeof(enum_lv_flex_flow_t_570427040):
      static :
        warning("Declaration of " & "enum_lv_flex_flow_t" &
            " exists but with different size")
    enum_lv_flex_flow_t
  else:
    enum_lv_flex_flow_t_570427040)
  lv_mem_monitor_t_570426427 = (when declared(lv_mem_monitor_t):
    when ownSizeof(lv_mem_monitor_t) != ownSizeof(lv_mem_monitor_t_570426426):
      static :
        warning("Declaration of " & "lv_mem_monitor_t" &
            " exists but with different size")
    lv_mem_monitor_t
  else:
    lv_mem_monitor_t_570426426)
  lv_key_t_570426867 = (when declared(lv_key_t):
    when ownSizeof(lv_key_t) != ownSizeof(lv_key_t_570426866):
      static :
        warning("Declaration of " & "lv_key_t" &
            " exists but with different size")
    lv_key_t
  else:
    lv_key_t_570426866)
  lv_style_const_prop_t_570426575 = (when declared(lv_style_const_prop_t):
    when ownSizeof(lv_style_const_prop_t) != ownSizeof(lv_style_const_prop_t_570426574):
      static :
        warning("Declaration of " & "lv_style_const_prop_t" &
            " exists but with different size")
    lv_style_const_prop_t
  else:
    lv_style_const_prop_t_570426574)
  lv_img_decoder_info_f_t_570426617 = (when declared(lv_img_decoder_info_f_t):
    when ownSizeof(lv_img_decoder_info_f_t) !=
        ownSizeof(lv_img_decoder_info_f_t_570426616):
      static :
        warning("Declaration of " & "lv_img_decoder_info_f_t" &
            " exists but with different size")
    lv_img_decoder_info_f_t
  else:
    lv_img_decoder_info_f_t_570426616)
  lv_group_refocus_policy_t_570426877 = (when declared(lv_group_refocus_policy_t):
    when ownSizeof(lv_group_refocus_policy_t) !=
        ownSizeof(lv_group_refocus_policy_t_570426876):
      static :
        warning("Declaration of " & "lv_group_refocus_policy_t" &
            " exists but with different size")
    lv_group_refocus_policy_t
  else:
    lv_group_refocus_policy_t_570426876)
  lv_anim_deleted_cb_t_570426455 = (when declared(lv_anim_deleted_cb_t):
    when ownSizeof(lv_anim_deleted_cb_t) != ownSizeof(lv_anim_deleted_cb_t_570426454):
      static :
        warning("Declaration of " & "lv_anim_deleted_cb_t" &
            " exists but with different size")
    lv_anim_deleted_cb_t
  else:
    lv_anim_deleted_cb_t_570426454)
  lv_textarea_t_570427027 = (when declared(lv_textarea_t):
    when ownSizeof(lv_textarea_t) != ownSizeof(lv_textarea_t_570427026):
      static :
        warning("Declaration of " & "lv_textarea_t" &
            " exists but with different size")
    lv_textarea_t
  else:
    lv_textarea_t_570427026)
  struct_lv_spangroup_t_570427189 = (when declared(struct_lv_spangroup_t):
    when ownSizeof(struct_lv_spangroup_t) != ownSizeof(struct_lv_spangroup_t_570427188):
      static :
        warning("Declaration of " & "struct_lv_spangroup_t" &
            " exists but with different size")
    struct_lv_spangroup_t
  else:
    struct_lv_spangroup_t_570427188)
  struct_lv_draw_mask_polygon_param_t_570426721 = (when declared(
      struct_lv_draw_mask_polygon_param_t):
    when ownSizeof(struct_lv_draw_mask_polygon_param_t) !=
        ownSizeof(struct_lv_draw_mask_polygon_param_t_570426720):
      static :
        warning("Declaration of " & "struct_lv_draw_mask_polygon_param_t" &
            " exists but with different size")
    struct_lv_draw_mask_polygon_param_t
  else:
    struct_lv_draw_mask_polygon_param_t_570426720)
  lv_btnmatrix_ctrl_t_570426999 = (when declared(lv_btnmatrix_ctrl_t):
    when ownSizeof(lv_btnmatrix_ctrl_t) != ownSizeof(lv_btnmatrix_ctrl_t_570426998):
      static :
        warning("Declaration of " & "lv_btnmatrix_ctrl_t" &
            " exists but with different size")
    lv_btnmatrix_ctrl_t
  else:
    lv_btnmatrix_ctrl_t_570426998)
  struct_lv_keyboard_t_570427093 = (when declared(struct_lv_keyboard_t):
    when ownSizeof(struct_lv_keyboard_t) != ownSizeof(struct_lv_keyboard_t_570427092):
      static :
        warning("Declaration of " & "struct_lv_keyboard_t" &
            " exists but with different size")
    struct_lv_keyboard_t
  else:
    struct_lv_keyboard_t_570427092)
when not declared(struct_lv_span_t):
  type
    struct_lv_span_t* = struct_lv_span_t_570427184
else:
  static :
    hint("Declaration of " & "struct_lv_span_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_chart_t):
  type
    struct_lv_chart_t* = struct_lv_chart_t_570427082
else:
  static :
    hint("Declaration of " & "struct_lv_chart_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_cover_res_t):
  type
    enum_lv_cover_res_t* = enum_lv_cover_res_t_570426822
else:
  static :
    hint("Declaration of " & "enum_lv_cover_res_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_draw_part_type_t):
  type
    lv_obj_draw_part_type_t* = lv_obj_draw_part_type_t_570426796
else:
  static :
    hint("Declaration of " & "lv_obj_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_event_t):
  type
    struct_lv_event_t* = struct_lv_event_t_570426846
else:
  static :
    hint("Declaration of " & "struct_lv_event_t" &
        " already exists, not redeclaring")
when not declared(lv_style_prop_t):
  type
    lv_style_prop_t* = lv_style_prop_t_570426564
else:
  static :
    hint("Declaration of " & "lv_style_prop_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_style_transition_dsc_t):
  type
    internal_lv_obj_style_transition_dsc_t* = internal_lv_obj_style_transition_dsc_t_570426820
else:
  static :
    hint("Declaration of " & "internal_lv_obj_style_transition_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_grad_dsc_t):
  type
    lv_grad_dsc_t* = lv_grad_dsc_t_570426556
else:
  static :
    hint("Declaration of " & "lv_grad_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_exec_xcb_t):
  type
    lv_anim_exec_xcb_t* = lv_anim_exec_xcb_t_570426444
else:
  static :
    hint("Declaration of " & "lv_anim_exec_xcb_t" &
        " already exists, not redeclaring")
when not declared(lv_color_t):
  type
    lv_color_t* = lv_color_t_570426401
else:
  static :
    hint("Declaration of " & "lv_color_t" & " already exists, not redeclaring")
when not declared(lv_draw_mask_line_side_t):
  type
    lv_draw_mask_line_side_t* = lv_draw_mask_line_side_t_570426688
else:
  static :
    hint("Declaration of " & "lv_draw_mask_line_side_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_saved_t):
  type
    struct_lv_draw_mask_saved_t* = struct_lv_draw_mask_saved_t_570426678
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_saved_t" &
        " already exists, not redeclaring")
when not declared(lv_btn_t):
  type
    lv_btn_t* = lv_btn_t_570426934
else:
  static :
    hint("Declaration of " & "lv_btn_t" & " already exists, not redeclaring")
when not declared(struct_lv_cover_check_info_t):
  type
    struct_lv_cover_check_info_t* = struct_lv_cover_check_info_t_570426862
else:
  static :
    hint("Declaration of " & "struct_lv_cover_check_info_t" &
        " already exists, not redeclaring")
when not declared(lv_bar_draw_part_type_t):
  type
    lv_bar_draw_part_type_t* = lv_bar_draw_part_type_t_570426986
else:
  static :
    hint("Declaration of " & "lv_bar_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_ll_t):
  type
    lv_ll_t* = lv_ll_t_570426742
else:
  static :
    hint("Declaration of " & "lv_ll_t" & " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_fade_param_t):
  type
    struct_lv_draw_mask_fade_param_t* = struct_lv_draw_mask_fade_param_t_570426712
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_fade_param_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_fs_file_t):
  type
    struct_lv_fs_file_t* = struct_lv_fs_file_t_570426606
else:
  static :
    hint("Declaration of " & "struct_lv_fs_file_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_disp_t):
  type
    struct_lv_disp_t* = struct_lv_disp_t_570426756
else:
  static :
    hint("Declaration of " & "struct_lv_disp_t" &
        " already exists, not redeclaring")
when not declared(lv_tileview_tile_t):
  type
    lv_tileview_tile_t* = lv_tileview_tile_t_570427152
else:
  static :
    hint("Declaration of " & "lv_tileview_tile_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_flex_align_t):
  type
    enum_lv_flex_align_t* = enum_lv_flex_align_t_570427036
else:
  static :
    hint("Declaration of " & "enum_lv_flex_align_t" &
        " already exists, not redeclaring")
when not declared(lv_grid_align_t):
  type
    lv_grid_align_t* = lv_grid_align_t_570427046
else:
  static :
    hint("Declaration of " & "lv_grid_align_t" &
        " already exists, not redeclaring")
when not declared(lv_fs_mode_t):
  type
    lv_fs_mode_t* = lv_fs_mode_t_570426592
else:
  static :
    hint("Declaration of " & "lv_fs_mode_t" & " already exists, not redeclaring")
when not declared(struct_lv_textarea_t):
  type
    struct_lv_textarea_t* = struct_lv_textarea_t_570427024
else:
  static :
    hint("Declaration of " & "struct_lv_textarea_t" &
        " already exists, not redeclaring")
when not declared(lv_text_align_t):
  type
    lv_text_align_t* = lv_text_align_t_570426536
else:
  static :
    hint("Declaration of " & "lv_text_align_t" &
        " already exists, not redeclaring")
when not declared(lv_border_side_t):
  type
    lv_border_side_t* = lv_border_side_t_570426544
else:
  static :
    hint("Declaration of " & "lv_border_side_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_indev_proc_t):
  type
    internal_lv_indev_proc_t* = internal_lv_indev_proc_t_570426780
else:
  static :
    hint("Declaration of " & "internal_lv_indev_proc_t" &
        " already exists, not redeclaring")
when not declared(lv_color8_t):
  type
    lv_color8_t* = lv_color8_t_570426504
else:
  static :
    hint("Declaration of " & "lv_color8_t" & " already exists, not redeclaring")
when not declared(lv_anim_ready_cb_t):
  type
    lv_anim_ready_cb_t* = lv_anim_ready_cb_t_570426448
else:
  static :
    hint("Declaration of " & "lv_anim_ready_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_disp_draw_buf_t):
  type
    struct_lv_disp_draw_buf_t* = struct_lv_disp_draw_buf_t_570426744
else:
  static :
    hint("Declaration of " & "struct_lv_disp_draw_buf_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_layer_type_t):
  type
    enum_lv_layer_type_t* = enum_lv_layer_type_t_570426826
else:
  static :
    hint("Declaration of " & "enum_lv_layer_type_t" &
        " already exists, not redeclaring")
when not declared(lv_meter_indicator_t):
  type
    lv_meter_indicator_t* = lv_meter_indicator_t_570427128
else:
  static :
    hint("Declaration of " & "lv_meter_indicator_t" &
        " already exists, not redeclaring")
when not declared(lv_log_level_t):
  type
    lv_log_level_t* = lv_log_level_t_570426412
else:
  static :
    hint("Declaration of " & "lv_log_level_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_bar_draw_part_type_t):
  type
    enum_lv_bar_draw_part_type_t* = enum_lv_bar_draw_part_type_t_570426984
else:
  static :
    hint("Declaration of " & "enum_lv_bar_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_img_cache_entry_t):
  type
    internal_lv_img_cache_entry_t* = internal_lv_img_cache_entry_t_570426634
else:
  static :
    hint("Declaration of " & "internal_lv_img_cache_entry_t" &
        " already exists, not redeclaring")
when not declared(lv_coord_t):
  type
    lv_coord_t* = lv_coord_t_570426466
else:
  static :
    hint("Declaration of " & "lv_coord_t" & " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_common_dsc_t):
  type
    struct_lv_draw_mask_common_dsc_t* = struct_lv_draw_mask_common_dsc_t_570426690
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_common_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_tree_walk_res_t):
  type
    lv_obj_tree_walk_res_t* = lv_obj_tree_walk_res_t_570426800
else:
  static :
    hint("Declaration of " & "lv_obj_tree_walk_res_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_colorwheel_t):
  type
    struct_lv_colorwheel_t* = struct_lv_colorwheel_t_570427160
else:
  static :
    hint("Declaration of " & "struct_lv_colorwheel_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_tileview_t):
  type
    struct_lv_tileview_t* = struct_lv_tileview_t_570427146
else:
  static :
    hint("Declaration of " & "struct_lv_tileview_t" &
        " already exists, not redeclaring")
when not declared(union_lv_color8_t):
  type
    union_lv_color8_t* = union_lv_color8_t_570426502
else:
  static :
    hint("Declaration of " & "union_lv_color8_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_event_code_t):
  type
    enum_lv_event_code_t* = enum_lv_event_code_t_570426850
else:
  static :
    hint("Declaration of " & "enum_lv_event_code_t" &
        " already exists, not redeclaring")
when not declared(lv_indev_drv_t):
  type
    lv_indev_drv_t* = lv_indev_drv_t_570426776
else:
  static :
    hint("Declaration of " & "lv_indev_drv_t" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_dsc_t):
  type
    lv_img_decoder_dsc_t* = lv_img_decoder_dsc_t_570426630
else:
  static :
    hint("Declaration of " & "lv_img_decoder_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_menu_mode_root_back_btn_t):
  type
    lv_menu_mode_root_back_btn_t* = lv_menu_mode_root_back_btn_t_570427098
else:
  static :
    hint("Declaration of " & "lv_menu_mode_root_back_btn_t" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_mode_t):
  type
    lv_keyboard_mode_t* = lv_keyboard_mode_t_570427090
else:
  static :
    hint("Declaration of " & "lv_keyboard_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_glyph_cache_t):
  type
    lv_font_fmt_txt_glyph_cache_t* = lv_font_fmt_txt_glyph_cache_t_570426916
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_glyph_cache_t" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_close_f_t):
  type
    lv_img_decoder_close_f_t* = lv_img_decoder_close_f_t_570426626
else:
  static :
    hint("Declaration of " & "lv_img_decoder_close_f_t" &
        " already exists, not redeclaring")
when not declared(lv_arc_t):
  type
    lv_arc_t* = lv_arc_t_570426926
else:
  static :
    hint("Declaration of " & "lv_arc_t" & " already exists, not redeclaring")
when not declared(lv_chart_type_t):
  type
    lv_chart_type_t* = lv_chart_type_t_570427064
else:
  static :
    hint("Declaration of " & "lv_chart_type_t" &
        " already exists, not redeclaring")
when not declared(lv_table_draw_part_type_t):
  type
    lv_table_draw_part_type_t* = lv_table_draw_part_type_t_570426964
else:
  static :
    hint("Declaration of " & "lv_table_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_fs_whence_t):
  type
    enum_lv_fs_whence_t* = enum_lv_fs_whence_t_570426594
else:
  static :
    hint("Declaration of " & "enum_lv_fs_whence_t" &
        " already exists, not redeclaring")
when not declared(lv_fs_dir_t):
  type
    lv_fs_dir_t* = lv_fs_dir_t_570426612
else:
  static :
    hint("Declaration of " & "lv_fs_dir_t" & " already exists, not redeclaring")
when not declared(lv_dropdown_list_t):
  type
    lv_dropdown_list_t* = lv_dropdown_list_t_570427016
else:
  static :
    hint("Declaration of " & "lv_dropdown_list_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_t):
  type
    struct_lv_font_t* = struct_lv_font_t_570426490
else:
  static :
    hint("Declaration of " & "struct_lv_font_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_animimg_t):
  type
    struct_lv_animimg_t* = struct_lv_animimg_t_570427050
else:
  static :
    hint("Declaration of " & "struct_lv_animimg_t" &
        " already exists, not redeclaring")
when not declared(lv_style_t):
  type
    lv_style_t* = lv_style_t_570426578
else:
  static :
    hint("Declaration of " & "lv_style_t" & " already exists, not redeclaring")
when not declared(lv_img_decoder_read_line_f_t):
  type
    lv_img_decoder_read_line_f_t* = lv_img_decoder_read_line_f_t_570426624
else:
  static :
    hint("Declaration of " & "lv_img_decoder_read_line_f_t" &
        " already exists, not redeclaring")
when not declared(lv_sqrt_res_t):
  type
    lv_sqrt_res_t* = lv_sqrt_res_t_570426422
else:
  static :
    hint("Declaration of " & "lv_sqrt_res_t" &
        " already exists, not redeclaring")
when not declared(lv_color_int_t):
  type
    lv_color_int_t* = lv_color_int_t_570426514
else:
  static :
    hint("Declaration of " & "lv_color_int_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_scr_load_anim_t):
  type
    enum_lv_scr_load_anim_t* = enum_lv_scr_load_anim_t_570426888
else:
  static :
    hint("Declaration of " & "enum_lv_scr_load_anim_t" &
        " already exists, not redeclaring")
when not declared(lv_indev_state_t):
  type
    lv_indev_state_t* = lv_indev_state_t_570426768
else:
  static :
    hint("Declaration of " & "lv_indev_state_t" &
        " already exists, not redeclaring")
when not declared(lv_slider_mode_t):
  type
    lv_slider_mode_t* = lv_slider_mode_t_570426988
else:
  static :
    hint("Declaration of " & "lv_slider_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_grad_dir_t):
  type
    lv_grad_dir_t* = lv_grad_dir_t_570426546
else:
  static :
    hint("Declaration of " & "lv_grad_dir_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_slider_draw_part_type_t):
  type
    enum_lv_slider_draw_part_type_t* = enum_lv_slider_draw_part_type_t_570426994
else:
  static :
    hint("Declaration of " & "enum_lv_slider_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_draw_part_dsc_t):
  type
    lv_obj_draw_part_dsc_t* = lv_obj_draw_part_dsc_t_570426834
else:
  static :
    hint("Declaration of " & "lv_obj_draw_part_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_menu_load_page_event_data_t):
  type
    lv_menu_load_page_event_data_t* = lv_menu_load_page_event_data_t_570427102
else:
  static :
    hint("Declaration of " & "lv_menu_load_page_event_data_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_arc_t):
  type
    struct_lv_arc_t* = struct_lv_arc_t_570426924
else:
  static :
    hint("Declaration of " & "struct_lv_arc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_vaformat_t):
  type
    struct_lv_vaformat_t* = struct_lv_vaformat_t_570426460
else:
  static :
    hint("Declaration of " & "struct_lv_vaformat_t" &
        " already exists, not redeclaring")
when not declared(lv_blend_mode_t):
  type
    lv_blend_mode_t* = lv_blend_mode_t_570426540
else:
  static :
    hint("Declaration of " & "lv_blend_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_layout_dsc_t):
  type
    lv_layout_dsc_t* = lv_layout_dsc_t_570426642
else:
  static :
    hint("Declaration of " & "lv_layout_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_cover_res_t):
  type
    lv_cover_res_t* = lv_cover_res_t_570426824
else:
  static :
    hint("Declaration of " & "lv_cover_res_t" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_draw_part_type_t):
  type
    lv_btnmatrix_draw_part_type_t* = lv_btnmatrix_draw_part_type_t_570427008
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_color_filter_cb_t):
  type
    lv_color_filter_cb_t* = lv_color_filter_cb_t_570426522
else:
  static :
    hint("Declaration of " & "lv_color_filter_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_indev_t):
  type
    struct_lv_indev_t* = struct_lv_indev_t_570426782
else:
  static :
    hint("Declaration of " & "struct_lv_indev_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_anim_t):
  type
    struct_lv_anim_t* = struct_lv_anim_t_570426442
else:
  static :
    hint("Declaration of " & "struct_lv_anim_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_class_t):
  type
    lv_obj_class_t* = lv_obj_class_t_570426848
else:
  static :
    hint("Declaration of " & "lv_obj_class_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_img_decoder_t):
  type
    struct_lv_img_decoder_t* = struct_lv_img_decoder_t_570426618
else:
  static :
    hint("Declaration of " & "struct_lv_img_decoder_t" &
        " already exists, not redeclaring")
when not declared(lv_calendar_date_t):
  type
    lv_calendar_date_t* = lv_calendar_date_t_570427058
else:
  static :
    hint("Declaration of " & "lv_calendar_date_t" &
        " already exists, not redeclaring")
when not declared(lv_gradient_stop_t):
  type
    lv_gradient_stop_t* = lv_gradient_stop_t_570426552
else:
  static :
    hint("Declaration of " & "lv_gradient_stop_t" &
        " already exists, not redeclaring")
when not declared(lv_flex_flow_t):
  type
    lv_flex_flow_t* = lv_flex_flow_t_570427042
else:
  static :
    hint("Declaration of " & "lv_flex_flow_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_img_header_t):
  type
    struct_lv_img_header_t* = struct_lv_img_header_t_570426582
else:
  static :
    hint("Declaration of " & "struct_lv_img_header_t" &
        " already exists, not redeclaring")
when not declared(lv_chart_cursor_t):
  type
    lv_chart_cursor_t* = lv_chart_cursor_t_570427076
else:
  static :
    hint("Declaration of " & "lv_chart_cursor_t" &
        " already exists, not redeclaring")
when not declared(lv_led_t):
  type
    lv_led_t* = lv_led_t_570427166
else:
  static :
    hint("Declaration of " & "lv_led_t" & " already exists, not redeclaring")
when not declared(lv_anim_get_value_cb_t):
  type
    lv_anim_get_value_cb_t* = lv_anim_get_value_cb_t_570426452
else:
  static :
    hint("Declaration of " & "lv_anim_get_value_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_color_hsv_t):
  type
    struct_lv_color_hsv_t* = struct_lv_color_hsv_t_570426516
else:
  static :
    hint("Declaration of " & "struct_lv_color_hsv_t" &
        " already exists, not redeclaring")
when not declared(lv_event_cb_t):
  type
    lv_event_cb_t* = lv_event_cb_t_570426856
else:
  static :
    hint("Declaration of " & "lv_event_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_menu_load_page_event_data_t):
  type
    struct_lv_menu_load_page_event_data_t* = struct_lv_menu_load_page_event_data_t_570427100
else:
  static :
    hint("Declaration of " & "struct_lv_menu_load_page_event_data_t" &
        " already exists, not redeclaring")
when not declared(lv_table_t):
  type
    lv_table_t* = lv_table_t_570426960
else:
  static :
    hint("Declaration of " & "lv_table_t" & " already exists, not redeclaring")
when not declared(struct_lv_mem_buf_t):
  type
    struct_lv_mem_buf_t* = struct_lv_mem_buf_t_570426428
else:
  static :
    hint("Declaration of " & "struct_lv_mem_buf_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_enable_t):
  type
    lv_anim_enable_t* = lv_anim_enable_t_570426438
else:
  static :
    hint("Declaration of " & "lv_anim_enable_t" &
        " already exists, not redeclaring")
when not declared(lv_fs_file_cache_t):
  type
    lv_fs_file_cache_t* = lv_fs_file_cache_t_570426604
else:
  static :
    hint("Declaration of " & "lv_fs_file_cache_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_obj_spec_attr_t):
  type
    struct_lv_obj_spec_attr_t* = struct_lv_obj_spec_attr_t_570426878
else:
  static :
    hint("Declaration of " & "struct_lv_obj_spec_attr_t" &
        " already exists, not redeclaring")
when not declared(lv_table_cell_t):
  type
    lv_table_cell_t* = lv_table_cell_t_570426956
else:
  static :
    hint("Declaration of " & "lv_table_cell_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_point_t):
  type
    struct_lv_point_t* = struct_lv_point_t_570426468
else:
  static :
    hint("Declaration of " & "struct_lv_point_t" &
        " already exists, not redeclaring")
when not declared(lv_label_long_mode_t):
  type
    lv_label_long_mode_t* = lv_label_long_mode_t_570426942
else:
  static :
    hint("Declaration of " & "lv_label_long_mode_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_led_t):
  type
    struct_lv_led_t* = struct_lv_led_t_570427164
else:
  static :
    hint("Declaration of " & "struct_lv_led_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_msgbox_t):
  type
    struct_lv_msgbox_t* = struct_lv_msgbox_t_570427116
else:
  static :
    hint("Declaration of " & "struct_lv_msgbox_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_grad_dsc_t):
  type
    struct_lv_grad_dsc_t* = struct_lv_grad_dsc_t_570426554
else:
  static :
    hint("Declaration of " & "struct_lv_grad_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_style_res_t):
  type
    lv_style_res_t* = lv_style_res_t_570426566
else:
  static :
    hint("Declaration of " & "lv_style_res_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_hit_test_info_t):
  type
    struct_lv_hit_test_info_t* = struct_lv_hit_test_info_t_570426858
else:
  static :
    hint("Declaration of " & "struct_lv_hit_test_info_t" &
        " already exists, not redeclaring")
when not declared(lv_span_t):
  type
    lv_span_t* = lv_span_t_570427186
else:
  static :
    hint("Declaration of " & "lv_span_t" & " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_radius_circle_dsc_t):
  type
    struct_lv_draw_mask_radius_circle_dsc_t* = struct_lv_draw_mask_radius_circle_dsc_t_570426702
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_radius_circle_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_img_size_mode_t):
  type
    lv_img_size_mode_t* = lv_img_size_mode_t_570426940
else:
  static :
    hint("Declaration of " & "lv_img_size_mode_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_checkbox_t):
  type
    struct_lv_checkbox_t* = struct_lv_checkbox_t_570426966
else:
  static :
    hint("Declaration of " & "struct_lv_checkbox_t" &
        " already exists, not redeclaring")
when not declared(lv_hit_test_info_t):
  type
    lv_hit_test_info_t* = lv_hit_test_info_t_570426860
else:
  static :
    hint("Declaration of " & "lv_hit_test_info_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_table_cell_t):
  type
    struct_lv_table_cell_t* = struct_lv_table_cell_t_570426954
else:
  static :
    hint("Declaration of " & "struct_lv_table_cell_t" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_t):
  type
    lv_msgbox_t* = lv_msgbox_t_570427118
else:
  static :
    hint("Declaration of " & "lv_msgbox_t" & " already exists, not redeclaring")
when not declared(lv_draw_arc_dsc_t):
  type
    lv_draw_arc_dsc_t* = lv_draw_arc_dsc_t_570426674
else:
  static :
    hint("Declaration of " & "lv_draw_arc_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_t):
  type
    lv_spangroup_t* = lv_spangroup_t_570427190
else:
  static :
    hint("Declaration of " & "lv_spangroup_t" &
        " already exists, not redeclaring")
when not declared(union_lv_color1_t):
  type
    union_lv_color1_t* = union_lv_color1_t_570426498
else:
  static :
    hint("Declaration of " & "union_lv_color1_t" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_t):
  type
    lv_img_decoder_t* = lv_img_decoder_t_570426628
else:
  static :
    hint("Declaration of " & "lv_img_decoder_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_img_dsc_t):
  type
    lv_draw_img_dsc_t* = lv_draw_img_dsc_t_570426666
else:
  static :
    hint("Declaration of " & "lv_draw_img_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_meter_t):
  type
    lv_meter_t* = lv_meter_t_570427132
else:
  static :
    hint("Declaration of " & "lv_meter_t" & " already exists, not redeclaring")
when not declared(struct_lv_table_t):
  type
    struct_lv_table_t* = struct_lv_table_t_570426958
else:
  static :
    hint("Declaration of " & "struct_lv_table_t" &
        " already exists, not redeclaring")
when not declared(lv_menu_page_t):
  type
    lv_menu_page_t* = lv_menu_page_t_570427114
else:
  static :
    hint("Declaration of " & "lv_menu_page_t" &
        " already exists, not redeclaring")
when not declared(lv_img_t):
  type
    lv_img_t* = lv_img_t_570426938
else:
  static :
    hint("Declaration of " & "lv_img_t" & " already exists, not redeclaring")
when not declared(lv_fs_file_t):
  type
    lv_fs_file_t* = lv_fs_file_t_570426608
else:
  static :
    hint("Declaration of " & "lv_fs_file_t" & " already exists, not redeclaring")
when not declared(lv_palette_t):
  type
    lv_palette_t* = lv_palette_t_570426530
else:
  static :
    hint("Declaration of " & "lv_palette_t" & " already exists, not redeclaring")
when not declared(lv_async_cb_t):
  type
    lv_async_cb_t* = lv_async_cb_t_570426434
else:
  static :
    hint("Declaration of " & "lv_async_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_bar_mode_t):
  type
    lv_bar_mode_t* = lv_bar_mode_t_570426974
else:
  static :
    hint("Declaration of " & "lv_bar_mode_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_ctx_t):
  type
    struct_lv_draw_ctx_t* = struct_lv_draw_ctx_t_570426654
else:
  static :
    hint("Declaration of " & "struct_lv_draw_ctx_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_t):
  type
    struct_lv_draw_mask_t* = struct_lv_draw_mask_t_570426730
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_t" &
        " already exists, not redeclaring")
when not declared(lv_align_t):
  type
    lv_align_t* = lv_align_t_570426476
else:
  static :
    hint("Declaration of " & "lv_align_t" & " already exists, not redeclaring")
when not declared(lv_font_subpx_t):
  type
    lv_font_subpx_t* = lv_font_subpx_t_570426494
else:
  static :
    hint("Declaration of " & "lv_font_subpx_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_btnmatrix_t):
  type
    struct_lv_btnmatrix_t* = struct_lv_btnmatrix_t_570427002
else:
  static :
    hint("Declaration of " & "struct_lv_btnmatrix_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_obj_t):
  type
    struct_lv_obj_t* = struct_lv_obj_t_570426638
else:
  static :
    hint("Declaration of " & "struct_lv_obj_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_checkbox_draw_part_type_t):
  type
    enum_lv_checkbox_draw_part_type_t* = enum_lv_checkbox_draw_part_type_t_570426970
else:
  static :
    hint("Declaration of " & "enum_lv_checkbox_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_span_mode_t):
  type
    lv_span_mode_t* = lv_span_mode_t_570427182
else:
  static :
    hint("Declaration of " & "lv_span_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_grad_t):
  type
    lv_grad_t* = lv_grad_t_570426648
else:
  static :
    hint("Declaration of " & "lv_grad_t" & " already exists, not redeclaring")
when not declared(lv_win_t):
  type
    lv_win_t* = lv_win_t_570427156
else:
  static :
    hint("Declaration of " & "lv_win_t" & " already exists, not redeclaring")
when not declared(lv_timer_t):
  type
    lv_timer_t* = lv_timer_t_570426418
else:
  static :
    hint("Declaration of " & "lv_timer_t" & " already exists, not redeclaring")
when not declared(struct_lv_indev_drv_t):
  type
    struct_lv_indev_drv_t* = struct_lv_indev_drv_t_570426774
else:
  static :
    hint("Declaration of " & "struct_lv_indev_drv_t" &
        " already exists, not redeclaring")
when not declared(lv_dir_t):
  type
    lv_dir_t* = lv_dir_t_570426478
else:
  static :
    hint("Declaration of " & "lv_dir_t" & " already exists, not redeclaring")
when not declared(enum_lv_style_state_cmp_t):
  type
    enum_lv_style_state_cmp_t* = enum_lv_style_state_cmp_t_570426808
else:
  static :
    hint("Declaration of " & "enum_lv_style_state_cmp_t" &
        " already exists, not redeclaring")
when not declared(lv_slider_t):
  type
    lv_slider_t* = lv_slider_t_570426992
else:
  static :
    hint("Declaration of " & "lv_slider_t" & " already exists, not redeclaring")
when not declared(lv_meter_indicator_type_t):
  type
    lv_meter_indicator_type_t* = lv_meter_indicator_type_t_570427124
else:
  static :
    hint("Declaration of " & "lv_meter_indicator_type_t" &
        " already exists, not redeclaring")
when not declared(lv_scrollbar_mode_t):
  type
    lv_scrollbar_mode_t* = lv_scrollbar_mode_t_570426804
else:
  static :
    hint("Declaration of " & "lv_scrollbar_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_line_t):
  type
    lv_line_t* = lv_line_t_570426950
else:
  static :
    hint("Declaration of " & "lv_line_t" & " already exists, not redeclaring")
when not declared(lv_meter_scale_t):
  type
    lv_meter_scale_t* = lv_meter_scale_t_570427122
else:
  static :
    hint("Declaration of " & "lv_meter_scale_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_class_editable_t):
  type
    lv_obj_class_editable_t* = lv_obj_class_editable_t_570426838
else:
  static :
    hint("Declaration of " & "lv_obj_class_editable_t" &
        " already exists, not redeclaring")
when not declared(lv_chart_draw_part_type_t):
  type
    lv_chart_draw_part_type_t* = lv_chart_draw_part_type_t_570427088
else:
  static :
    hint("Declaration of " & "lv_chart_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_flag_t):
  type
    lv_obj_flag_t* = lv_obj_flag_t_570426792
else:
  static :
    hint("Declaration of " & "lv_obj_flag_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_obj_draw_part_type_t):
  type
    enum_lv_obj_draw_part_type_t* = enum_lv_obj_draw_part_type_t_570426794
else:
  static :
    hint("Declaration of " & "enum_lv_obj_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_t):
  type
    lv_anim_t* = lv_anim_t_570426456
else:
  static :
    hint("Declaration of " & "lv_anim_t" & " already exists, not redeclaring")
when not declared(lv_calendar_t):
  type
    lv_calendar_t* = lv_calendar_t_570427062
else:
  static :
    hint("Declaration of " & "lv_calendar_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_fmt_txt_glyph_cache_t):
  type
    struct_lv_font_fmt_txt_glyph_cache_t* = struct_lv_font_fmt_txt_glyph_cache_t_570426914
else:
  static :
    hint("Declaration of " & "struct_lv_font_fmt_txt_glyph_cache_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_calendar_t):
  type
    struct_lv_calendar_t* = struct_lv_calendar_t_570427060
else:
  static :
    hint("Declaration of " & "struct_lv_calendar_t" &
        " already exists, not redeclaring")
when not declared(lv_dither_mode_t):
  type
    lv_dither_mode_t* = lv_dither_mode_t_570426548
else:
  static :
    hint("Declaration of " & "lv_dither_mode_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_menu_page_t):
  type
    struct_lv_menu_page_t* = struct_lv_menu_page_t_570427112
else:
  static :
    hint("Declaration of " & "struct_lv_menu_page_t" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_t):
  type
    lv_colorwheel_t* = lv_colorwheel_t_570427162
else:
  static :
    hint("Declaration of " & "lv_colorwheel_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_glyph_dsc_t):
  type
    struct_lv_font_glyph_dsc_t* = struct_lv_font_glyph_dsc_t_570426488
else:
  static :
    hint("Declaration of " & "struct_lv_font_glyph_dsc_t" &
        " already exists, not redeclaring")
when not declared(union_lv_color16_t):
  type
    union_lv_color16_t* = union_lv_color16_t_570426506
else:
  static :
    hint("Declaration of " & "union_lv_color16_t" &
        " already exists, not redeclaring")
when not declared(union_lv_style_value_t):
  type
    union_lv_style_value_t* = union_lv_style_value_t_570426558
else:
  static :
    hint("Declaration of " & "union_lv_style_value_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_map_param_t):
  type
    struct_lv_draw_mask_map_param_t* = struct_lv_draw_mask_map_param_t_570426716
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_map_param_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_angle_param_t):
  type
    struct_lv_draw_mask_angle_param_t* = struct_lv_draw_mask_angle_param_t_570426698
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_angle_param_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_obj_tree_walk_res_t):
  type
    enum_lv_obj_tree_walk_res_t* = enum_lv_obj_tree_walk_res_t_570426798
else:
  static :
    hint("Declaration of " & "enum_lv_obj_tree_walk_res_t" &
        " already exists, not redeclaring")
when not declared(lv_checkbox_t):
  type
    lv_checkbox_t* = lv_checkbox_t_570426968
else:
  static :
    hint("Declaration of " & "lv_checkbox_t" &
        " already exists, not redeclaring")
when not declared(lv_color16_t):
  type
    lv_color16_t* = lv_color16_t_570426508
else:
  static :
    hint("Declaration of " & "lv_color16_t" & " already exists, not redeclaring")
when not declared(struct_lv_img_decoder_dsc_t):
  type
    struct_lv_img_decoder_dsc_t* = struct_lv_img_decoder_dsc_t_570426622
else:
  static :
    hint("Declaration of " & "struct_lv_img_decoder_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_dropdown_list_t):
  type
    struct_lv_dropdown_list_t* = struct_lv_dropdown_list_t_570427014
else:
  static :
    hint("Declaration of " & "struct_lv_dropdown_list_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_custom_exec_cb_t):
  type
    lv_anim_custom_exec_cb_t* = lv_anim_custom_exec_cb_t_570426446
else:
  static :
    hint("Declaration of " & "lv_anim_custom_exec_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_canvas_t):
  type
    struct_lv_canvas_t* = struct_lv_canvas_t_570427028
else:
  static :
    hint("Declaration of " & "struct_lv_canvas_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_gradient_cache_t):
  type
    struct_lv_gradient_cache_t* = struct_lv_gradient_cache_t_570426646
else:
  static :
    hint("Declaration of " & "struct_lv_gradient_cache_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_start_cb_t):
  type
    lv_anim_start_cb_t* = lv_anim_start_cb_t_570426450
else:
  static :
    hint("Declaration of " & "lv_anim_start_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_t):
  type
    lv_draw_mask_t* = lv_draw_mask_t_570426732
else:
  static :
    hint("Declaration of " & "lv_draw_mask_t" &
        " already exists, not redeclaring")
when not declared(lv_fs_whence_t):
  type
    lv_fs_whence_t* = lv_fs_whence_t_570426596
else:
  static :
    hint("Declaration of " & "lv_fs_whence_t" &
        " already exists, not redeclaring")
when not declared(lv_state_t):
  type
    lv_state_t* = lv_state_t_570426788
else:
  static :
    hint("Declaration of " & "lv_state_t" & " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_kern_classes_t):
  type
    lv_font_fmt_txt_kern_classes_t* = lv_font_fmt_txt_kern_classes_t_570426908
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_kern_classes_t" &
        " already exists, not redeclaring")
when not declared(lv_scr_load_anim_t):
  type
    lv_scr_load_anim_t* = lv_scr_load_anim_t_570426890
else:
  static :
    hint("Declaration of " & "lv_scr_load_anim_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_cmap_t):
  type
    lv_font_fmt_txt_cmap_t* = lv_font_fmt_txt_cmap_t_570426900
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_cmap_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_bar_anim_t):
  type
    struct_lv_bar_anim_t* = struct_lv_bar_anim_t_570426976
else:
  static :
    hint("Declaration of " & "struct_lv_bar_anim_t" &
        " already exists, not redeclaring")
when not declared(lv_scroll_snap_t):
  type
    lv_scroll_snap_t* = lv_scroll_snap_t_570426806
else:
  static :
    hint("Declaration of " & "lv_scroll_snap_t" &
        " already exists, not redeclaring")
when not declared(lv_timer_cb_t):
  type
    lv_timer_cb_t* = lv_timer_cb_t_570426414
else:
  static :
    hint("Declaration of " & "lv_timer_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_color32_t):
  type
    lv_color32_t* = lv_color32_t_570426512
else:
  static :
    hint("Declaration of " & "lv_color32_t" & " already exists, not redeclaring")
when not declared(struct_lv_style_const_prop_t):
  type
    struct_lv_style_const_prop_t* = struct_lv_style_const_prop_t_570426572
else:
  static :
    hint("Declaration of " & "struct_lv_style_const_prop_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_layer_ctx_t):
  type
    lv_draw_layer_ctx_t* = lv_draw_layer_ctx_t_570426734
else:
  static :
    hint("Declaration of " & "lv_draw_layer_ctx_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_type_t):
  type
    lv_draw_mask_type_t* = lv_draw_mask_type_t_570426684
else:
  static :
    hint("Declaration of " & "lv_draw_mask_type_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_line_param_t):
  type
    lv_draw_mask_line_param_t* = lv_draw_mask_line_param_t_570426696
else:
  static :
    hint("Declaration of " & "lv_draw_mask_line_param_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_spinbox_t):
  type
    struct_lv_spinbox_t* = struct_lv_spinbox_t_570427138
else:
  static :
    hint("Declaration of " & "struct_lv_spinbox_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_group_refocus_policy_t):
  type
    enum_lv_group_refocus_policy_t* = enum_lv_group_refocus_policy_t_570426874
else:
  static :
    hint("Declaration of " & "enum_lv_group_refocus_policy_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_radius_param_t):
  type
    lv_draw_mask_radius_param_t* = lv_draw_mask_radius_param_t_570426710
else:
  static :
    hint("Declaration of " & "lv_draw_mask_radius_param_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_glyph_dsc_t):
  type
    lv_font_fmt_txt_glyph_dsc_t* = lv_font_fmt_txt_glyph_dsc_t_570426894
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_glyph_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_line_dsc_t):
  type
    lv_draw_line_dsc_t* = lv_draw_line_dsc_t_570426670
else:
  static :
    hint("Declaration of " & "lv_draw_line_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_t):
  type
    lv_keyboard_t* = lv_keyboard_t_570427094
else:
  static :
    hint("Declaration of " & "lv_keyboard_t" &
        " already exists, not redeclaring")
when not declared(lv_img_src_t):
  type
    lv_img_src_t* = lv_img_src_t_570426614
else:
  static :
    hint("Declaration of " & "lv_img_src_t" & " already exists, not redeclaring")
when not declared(struct_lv_tabview_t):
  type
    struct_lv_tabview_t* = struct_lv_tabview_t_570427142
else:
  static :
    hint("Declaration of " & "struct_lv_tabview_t" &
        " already exists, not redeclaring")
when not declared(lv_disp_drv_t):
  type
    lv_disp_drv_t* = lv_disp_drv_t_570426754
else:
  static :
    hint("Declaration of " & "lv_disp_drv_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_line_dsc_t):
  type
    struct_lv_draw_line_dsc_t* = struct_lv_draw_line_dsc_t_570426668
else:
  static :
    hint("Declaration of " & "struct_lv_draw_line_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_tree_walk_cb_t):
  type
    lv_obj_tree_walk_cb_t* = lv_obj_tree_walk_cb_t_570426802
else:
  static :
    hint("Declaration of " & "lv_obj_tree_walk_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_t):
  type
    lv_obj_t* = lv_obj_t_570426882
else:
  static :
    hint("Declaration of " & "lv_obj_t" & " already exists, not redeclaring")
when not declared(lv_layer_type_t):
  type
    lv_layer_type_t* = lv_layer_type_t_570426828
else:
  static :
    hint("Declaration of " & "lv_layer_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_label_dsc_t):
  type
    struct_lv_draw_label_dsc_t* = struct_lv_draw_label_dsc_t_570426656
else:
  static :
    hint("Declaration of " & "struct_lv_draw_label_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_ll_t):
  type
    struct_lv_ll_t* = struct_lv_ll_t_570426740
else:
  static :
    hint("Declaration of " & "struct_lv_ll_t" &
        " already exists, not redeclaring")
when not declared(lv_indev_type_t):
  type
    lv_indev_type_t* = lv_indev_type_t_570426764
else:
  static :
    hint("Declaration of " & "lv_indev_type_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_obj_class_editable_t):
  type
    enum_lv_obj_class_editable_t* = enum_lv_obj_class_editable_t_570426836
else:
  static :
    hint("Declaration of " & "enum_lv_obj_class_editable_t" &
        " already exists, not redeclaring")
when not declared(lv_mem_buf_arr_t):
  type
    lv_mem_buf_arr_t* = lv_mem_buf_arr_t_570426432
else:
  static :
    hint("Declaration of " & "lv_mem_buf_arr_t" &
        " already exists, not redeclaring")
when not declared(lv_theme_apply_cb_t):
  type
    lv_theme_apply_cb_t* = lv_theme_apply_cb_t_570426884
else:
  static :
    hint("Declaration of " & "lv_theme_apply_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_area_t):
  type
    struct_lv_area_t* = struct_lv_area_t_570426472
else:
  static :
    hint("Declaration of " & "struct_lv_area_t" &
        " already exists, not redeclaring")
when not declared(lv_style_transition_dsc_t):
  type
    lv_style_transition_dsc_t* = lv_style_transition_dsc_t_570426570
else:
  static :
    hint("Declaration of " & "lv_style_transition_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_dsc_t):
  type
    lv_font_fmt_txt_dsc_t* = lv_font_fmt_txt_dsc_t_570426920
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_chart_axis_t):
  type
    lv_chart_axis_t* = lv_chart_axis_t_570427068
else:
  static :
    hint("Declaration of " & "lv_chart_axis_t" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_state_t):
  type
    lv_imgbtn_state_t* = lv_imgbtn_state_t_570427174
else:
  static :
    hint("Declaration of " & "lv_imgbtn_state_t" &
        " already exists, not redeclaring")
when not declared(lv_label_t):
  type
    lv_label_t* = lv_label_t_570426946
else:
  static :
    hint("Declaration of " & "lv_label_t" & " already exists, not redeclaring")
when not declared(lv_chart_series_t):
  type
    lv_chart_series_t* = lv_chart_series_t_570427072
else:
  static :
    hint("Declaration of " & "lv_chart_series_t" &
        " already exists, not redeclaring")
when not declared(lv_disp_rot_t):
  type
    lv_disp_rot_t* = lv_disp_rot_t_570426750
else:
  static :
    hint("Declaration of " & "lv_disp_rot_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_grid_align_t):
  type
    enum_lv_grid_align_t* = enum_lv_grid_align_t_570427044
else:
  static :
    hint("Declaration of " & "enum_lv_grid_align_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_bar_anim_t):
  type
    internal_lv_bar_anim_t* = internal_lv_bar_anim_t_570426978
else:
  static :
    hint("Declaration of " & "internal_lv_bar_anim_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_timer_t):
  type
    struct_lv_timer_t* = struct_lv_timer_t_570426416
else:
  static :
    hint("Declaration of " & "struct_lv_timer_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_map_param_t):
  type
    lv_draw_mask_map_param_t* = lv_draw_mask_map_param_t_570426718
else:
  static :
    hint("Declaration of " & "lv_draw_mask_map_param_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_polygon_param_t):
  type
    lv_draw_mask_polygon_param_t* = lv_draw_mask_polygon_param_t_570426722
else:
  static :
    hint("Declaration of " & "lv_draw_mask_polygon_param_t" &
        " already exists, not redeclaring")
when not declared(lv_chart_update_mode_t):
  type
    lv_chart_update_mode_t* = lv_chart_update_mode_t_570427066
else:
  static :
    hint("Declaration of " & "lv_chart_update_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_res_t):
  type
    lv_draw_mask_res_t* = lv_draw_mask_res_t_570426676
else:
  static :
    hint("Declaration of " & "lv_draw_mask_res_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_img_t):
  type
    struct_lv_img_t* = struct_lv_img_t_570426936
else:
  static :
    hint("Declaration of " & "struct_lv_img_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_led_draw_part_type_t):
  type
    enum_lv_led_draw_part_type_t* = enum_lv_led_draw_part_type_t_570427168
else:
  static :
    hint("Declaration of " & "enum_lv_led_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_chart_tick_dsc_t):
  type
    struct_lv_chart_tick_dsc_t* = struct_lv_chart_tick_dsc_t_570427078
else:
  static :
    hint("Declaration of " & "struct_lv_chart_tick_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_img_cf_t):
  type
    lv_img_cf_t* = lv_img_cf_t_570426580
else:
  static :
    hint("Declaration of " & "lv_img_cf_t" & " already exists, not redeclaring")
when not declared(lv_img_dsc_t):
  type
    lv_img_dsc_t* = lv_img_dsc_t_570426588
else:
  static :
    hint("Declaration of " & "lv_img_dsc_t" & " already exists, not redeclaring")
when not declared(lv_roller_mode_t):
  type
    lv_roller_mode_t* = lv_roller_mode_t_570427018
else:
  static :
    hint("Declaration of " & "lv_roller_mode_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_draw_mask_common_dsc_t):
  type
    internal_lv_draw_mask_common_dsc_t* = internal_lv_draw_mask_common_dsc_t_570426692
else:
  static :
    hint("Declaration of " & "internal_lv_draw_mask_common_dsc_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_anim_enable_t):
  type
    enum_lv_anim_enable_t* = enum_lv_anim_enable_t_570426436
else:
  static :
    hint("Declaration of " & "enum_lv_anim_enable_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_obj_draw_part_dsc_t):
  type
    struct_lv_obj_draw_part_dsc_t* = struct_lv_obj_draw_part_dsc_t_570426830
else:
  static :
    hint("Declaration of " & "struct_lv_obj_draw_part_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_xcb_t):
  type
    lv_draw_mask_xcb_t* = lv_draw_mask_xcb_t_570426686
else:
  static :
    hint("Declaration of " & "lv_draw_mask_xcb_t" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_t):
  type
    lv_imgbtn_t* = lv_imgbtn_t_570427178
else:
  static :
    hint("Declaration of " & "lv_imgbtn_t" & " already exists, not redeclaring")
when not declared(lv_layout_update_cb_t):
  type
    lv_layout_update_cb_t* = lv_layout_update_cb_t_570426636
else:
  static :
    hint("Declaration of " & "lv_layout_update_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_arc_dsc_t):
  type
    struct_lv_draw_arc_dsc_t* = struct_lv_draw_arc_dsc_t_570426672
else:
  static :
    hint("Declaration of " & "struct_lv_draw_arc_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_ll_node_t):
  type
    lv_ll_node_t* = lv_ll_node_t_570426738
else:
  static :
    hint("Declaration of " & "lv_ll_node_t" & " already exists, not redeclaring")
when not declared(lv_color1_t):
  type
    lv_color1_t* = lv_color1_t_570426500
else:
  static :
    hint("Declaration of " & "lv_color1_t" & " already exists, not redeclaring")
when not declared(lv_part_t):
  type
    lv_part_t* = lv_part_t_570426790
else:
  static :
    hint("Declaration of " & "lv_part_t" & " already exists, not redeclaring")
when not declared(struct_lv_line_t):
  type
    struct_lv_line_t* = struct_lv_line_t_570426948
else:
  static :
    hint("Declaration of " & "struct_lv_line_t" &
        " already exists, not redeclaring")
when not declared(lv_animimg_t):
  type
    lv_animimg_t* = lv_animimg_t_570427052
else:
  static :
    hint("Declaration of " & "lv_animimg_t" & " already exists, not redeclaring")
when not declared(lv_tabview_t):
  type
    lv_tabview_t* = lv_tabview_t_570427144
else:
  static :
    hint("Declaration of " & "lv_tabview_t" & " already exists, not redeclaring")
when not declared(internal_lv_draw_mask_radius_circle_dsc_t):
  type
    internal_lv_draw_mask_radius_circle_dsc_t* = internal_lv_draw_mask_radius_circle_dsc_t_570426704
else:
  static :
    hint("Declaration of " & "internal_lv_draw_mask_radius_circle_dsc_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_disp_rot_t):
  type
    enum_lv_disp_rot_t* = enum_lv_disp_rot_t_570426748
else:
  static :
    hint("Declaration of " & "enum_lv_disp_rot_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_fmt_txt_dsc_t):
  type
    struct_lv_font_fmt_txt_dsc_t* = struct_lv_font_fmt_txt_dsc_t_570426918
else:
  static :
    hint("Declaration of " & "struct_lv_font_fmt_txt_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_img_header_t):
  type
    lv_img_header_t* = lv_img_header_t_570426584
else:
  static :
    hint("Declaration of " & "lv_img_header_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_layer_flags_t):
  type
    lv_draw_layer_flags_t* = lv_draw_layer_flags_t_570426726
else:
  static :
    hint("Declaration of " & "lv_draw_layer_flags_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_win_t):
  type
    struct_lv_win_t* = struct_lv_win_t_570427154
else:
  static :
    hint("Declaration of " & "struct_lv_win_t" &
        " already exists, not redeclaring")
when not declared(internal_keep_pedantic_happy):
  type
    internal_keep_pedantic_happy* = internal_keep_pedantic_happy_570427048
else:
  static :
    hint("Declaration of " & "internal_keep_pedantic_happy" &
        " already exists, not redeclaring")
when not declared(lv_led_draw_part_type_t):
  type
    lv_led_draw_part_type_t* = lv_led_draw_part_type_t_570427170
else:
  static :
    hint("Declaration of " & "lv_led_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_img_cache_entry_t):
  type
    struct_lv_img_cache_entry_t* = struct_lv_img_cache_entry_t_570426632
else:
  static :
    hint("Declaration of " & "struct_lv_img_cache_entry_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_btn_t):
  type
    struct_lv_btn_t* = struct_lv_btn_t_570426932
else:
  static :
    hint("Declaration of " & "struct_lv_btn_t" &
        " already exists, not redeclaring")
when not declared(lv_menu_history_t):
  type
    lv_menu_history_t* = lv_menu_history_t_570427106
else:
  static :
    hint("Declaration of " & "lv_menu_history_t" &
        " already exists, not redeclaring")
when not declared(lv_uintptr_t):
  type
    lv_uintptr_t* = lv_uintptr_t_570426408
else:
  static :
    hint("Declaration of " & "lv_uintptr_t" & " already exists, not redeclaring")
when not declared(struct_lv_chart_cursor_t):
  type
    struct_lv_chart_cursor_t* = struct_lv_chart_cursor_t_570427074
else:
  static :
    hint("Declaration of " & "struct_lv_chart_cursor_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_class_group_def_t):
  type
    lv_obj_class_group_def_t* = lv_obj_class_group_def_t_570426842
else:
  static :
    hint("Declaration of " & "lv_obj_class_group_def_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_obj_style_t):
  type
    struct_lv_obj_style_t* = struct_lv_obj_style_t_570426814
else:
  static :
    hint("Declaration of " & "struct_lv_obj_style_t" &
        " already exists, not redeclaring")
when not declared(lv_event_code_t):
  type
    lv_event_code_t* = lv_event_code_t_570426852
else:
  static :
    hint("Declaration of " & "lv_event_code_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_palette_t):
  type
    enum_lv_palette_t* = enum_lv_palette_t_570426528
else:
  static :
    hint("Declaration of " & "enum_lv_palette_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_rect_dsc_t):
  type
    lv_draw_rect_dsc_t* = lv_draw_rect_dsc_t_570426652
else:
  static :
    hint("Declaration of " & "lv_draw_rect_dsc_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_style_t):
  type
    internal_lv_obj_style_t* = internal_lv_obj_style_t_570426816
else:
  static :
    hint("Declaration of " & "internal_lv_obj_style_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_calendar_date_t):
  type
    struct_lv_calendar_date_t* = struct_lv_calendar_date_t_570427056
else:
  static :
    hint("Declaration of " & "struct_lv_calendar_date_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_cb_t):
  type
    lv_anim_path_cb_t* = lv_anim_path_cb_t_570426440
else:
  static :
    hint("Declaration of " & "lv_anim_path_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_area_t):
  type
    lv_area_t* = lv_area_t_570426474
else:
  static :
    hint("Declaration of " & "lv_area_t" & " already exists, not redeclaring")
when not declared(internal_lv_obj_spec_attr_t):
  type
    internal_lv_obj_spec_attr_t* = internal_lv_obj_spec_attr_t_570426880
else:
  static :
    hint("Declaration of " & "internal_lv_obj_spec_attr_t" &
        " already exists, not redeclaring")
when not declared(lv_obj_class_event_cb_t):
  type
    lv_obj_class_event_cb_t* = lv_obj_class_event_cb_t_570426844
else:
  static :
    hint("Declaration of " & "lv_obj_class_event_cb_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_draw_mask_saved_t):
  type
    internal_lv_draw_mask_saved_t* = internal_lv_draw_mask_saved_t_570426680
else:
  static :
    hint("Declaration of " & "internal_lv_draw_mask_saved_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_layout_dsc_t):
  type
    struct_lv_layout_dsc_t* = struct_lv_layout_dsc_t_570426640
else:
  static :
    hint("Declaration of " & "struct_lv_layout_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_text_cmd_state_t):
  type
    lv_text_cmd_state_t* = lv_text_cmd_state_t_570426534
else:
  static :
    hint("Declaration of " & "lv_text_cmd_state_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_font_fmt_txt_bitmap_format_t):
  type
    enum_lv_font_fmt_txt_bitmap_format_t* = enum_lv_font_fmt_txt_bitmap_format_t_570426910
else:
  static :
    hint("Declaration of " & "enum_lv_font_fmt_txt_bitmap_format_t" &
        " already exists, not redeclaring")
when not declared(uintptr_t):
  type
    uintptr_t* = uintptr_t_570426410
else:
  static :
    hint("Declaration of " & "uintptr_t" & " already exists, not redeclaring")
when not declared(lv_color_hsv_t):
  type
    lv_color_hsv_t* = lv_color_hsv_t_570426518
else:
  static :
    hint("Declaration of " & "lv_color_hsv_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_chart_draw_part_type_t):
  type
    enum_lv_chart_draw_part_type_t* = enum_lv_chart_draw_part_type_t_570427086
else:
  static :
    hint("Declaration of " & "enum_lv_chart_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_arc_mode_t):
  type
    lv_arc_mode_t* = lv_arc_mode_t_570426922
else:
  static :
    hint("Declaration of " & "lv_arc_mode_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_kern_pair_t):
  type
    lv_font_fmt_txt_kern_pair_t* = lv_font_fmt_txt_kern_pair_t_570426904
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_kern_pair_t" &
        " already exists, not redeclaring")
when not declared(lv_disp_draw_buf_t):
  type
    lv_disp_draw_buf_t* = lv_disp_draw_buf_t_570426746
else:
  static :
    hint("Declaration of " & "lv_disp_draw_buf_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_fade_param_t):
  type
    lv_draw_mask_fade_param_t* = lv_draw_mask_fade_param_t_570426714
else:
  static :
    hint("Declaration of " & "lv_draw_mask_fade_param_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_theme_t):
  type
    struct_lv_theme_t* = struct_lv_theme_t_570426758
else:
  static :
    hint("Declaration of " & "struct_lv_theme_t" &
        " already exists, not redeclaring")
when not declared(lv_table_cell_ctrl_t):
  type
    lv_table_cell_ctrl_t* = lv_table_cell_ctrl_t_570426952
else:
  static :
    hint("Declaration of " & "lv_table_cell_ctrl_t" &
        " already exists, not redeclaring")
when not declared(lv_event_t):
  type
    lv_event_t* = lv_event_t_570426854
else:
  static :
    hint("Declaration of " & "lv_event_t" & " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_radius_param_t):
  type
    struct_lv_draw_mask_radius_param_t* = struct_lv_draw_mask_radius_param_t_570426708
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_radius_param_t" &
        " already exists, not redeclaring")
when not declared(lv_group_focus_cb_t):
  type
    lv_group_focus_cb_t* = lv_group_focus_cb_t_570426868
else:
  static :
    hint("Declaration of " & "lv_group_focus_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_group_edge_cb_t):
  type
    lv_group_edge_cb_t* = lv_group_edge_cb_t_570426870
else:
  static :
    hint("Declaration of " & "lv_group_edge_cb_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_chart_series_t):
  type
    struct_lv_chart_series_t* = struct_lv_chart_series_t_570427070
else:
  static :
    hint("Declaration of " & "struct_lv_chart_series_t" &
        " already exists, not redeclaring")
when not declared(lv_cover_check_info_t):
  type
    lv_cover_check_info_t* = lv_cover_check_info_t_570426864
else:
  static :
    hint("Declaration of " & "lv_cover_check_info_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_menu_t):
  type
    struct_lv_menu_t* = struct_lv_menu_t_570427108
else:
  static :
    hint("Declaration of " & "struct_lv_menu_t" &
        " already exists, not redeclaring")
when not declared(lv_bar_t):
  type
    lv_bar_t* = lv_bar_t_570426982
else:
  static :
    hint("Declaration of " & "lv_bar_t" & " already exists, not redeclaring")
when not declared(lv_grad_color_t):
  type
    lv_grad_color_t* = lv_grad_color_t_570426644
else:
  static :
    hint("Declaration of " & "lv_grad_color_t" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_t):
  type
    lv_btnmatrix_t* = lv_btnmatrix_t_570427004
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_t" &
        " already exists, not redeclaring")
when not declared(lv_opa_t):
  type
    lv_opa_t* = lv_opa_t_570426520
else:
  static :
    hint("Declaration of " & "lv_opa_t" & " already exists, not redeclaring")
when not declared(internal_lv_style_state_cmp_t):
  type
    internal_lv_style_state_cmp_t* = internal_lv_style_state_cmp_t_570426810
else:
  static :
    hint("Declaration of " & "internal_lv_style_state_cmp_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_style_prop_t):
  type
    enum_lv_style_prop_t* = enum_lv_style_prop_t_570426562
else:
  static :
    hint("Declaration of " & "enum_lv_style_prop_t" &
        " already exists, not redeclaring")
when not declared(lv_roller_t):
  type
    lv_roller_t* = lv_roller_t_570427022
else:
  static :
    hint("Declaration of " & "lv_roller_t" & " already exists, not redeclaring")
when not declared(struct_lv_sqrt_res_t):
  type
    struct_lv_sqrt_res_t* = struct_lv_sqrt_res_t_570426420
else:
  static :
    hint("Declaration of " & "struct_lv_sqrt_res_t" &
        " already exists, not redeclaring")
when not declared(lv_chart_tick_dsc_t):
  type
    lv_chart_tick_dsc_t* = lv_chart_tick_dsc_t_570427080
else:
  static :
    hint("Declaration of " & "lv_chart_tick_dsc_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_btnmatrix_draw_part_type_t):
  type
    enum_lv_btnmatrix_draw_part_type_t* = enum_lv_btnmatrix_draw_part_type_t_570427006
else:
  static :
    hint("Declaration of " & "enum_lv_btnmatrix_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_fmt_txt_kern_classes_t):
  type
    struct_lv_font_fmt_txt_kern_classes_t* = struct_lv_font_fmt_txt_kern_classes_t_570426906
else:
  static :
    hint("Declaration of " & "struct_lv_font_fmt_txt_kern_classes_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_disp_drv_t):
  type
    struct_lv_disp_drv_t* = struct_lv_disp_drv_t_570426752
else:
  static :
    hint("Declaration of " & "struct_lv_disp_drv_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_label_t):
  type
    struct_lv_label_t* = struct_lv_label_t_570426944
else:
  static :
    hint("Declaration of " & "struct_lv_label_t" &
        " already exists, not redeclaring")
when not declared(lv_span_overflow_t):
  type
    lv_span_overflow_t* = lv_span_overflow_t_570427180
else:
  static :
    hint("Declaration of " & "lv_span_overflow_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_fs_drv_t):
  type
    struct_lv_fs_drv_t* = struct_lv_fs_drv_t_570426598
else:
  static :
    hint("Declaration of " & "struct_lv_fs_drv_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_imgbtn_state_t):
  type
    enum_lv_imgbtn_state_t* = enum_lv_imgbtn_state_t_570427172
else:
  static :
    hint("Declaration of " & "enum_lv_imgbtn_state_t" &
        " already exists, not redeclaring")
when not declared(lv_slider_draw_part_type_t):
  type
    lv_slider_draw_part_type_t* = lv_slider_draw_part_type_t_570426996
else:
  static :
    hint("Declaration of " & "lv_slider_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_switch_t):
  type
    lv_switch_t* = lv_switch_t_570427034
else:
  static :
    hint("Declaration of " & "lv_switch_t" & " already exists, not redeclaring")
when not declared(struct_lv_imgbtn_t):
  type
    struct_lv_imgbtn_t* = struct_lv_imgbtn_t_570427176
else:
  static :
    hint("Declaration of " & "struct_lv_imgbtn_t" &
        " already exists, not redeclaring")
when not declared(lv_indev_data_t):
  type
    lv_indev_data_t* = lv_indev_data_t_570426772
else:
  static :
    hint("Declaration of " & "lv_indev_data_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_meter_scale_t):
  type
    struct_lv_meter_scale_t* = struct_lv_meter_scale_t_570427120
else:
  static :
    hint("Declaration of " & "struct_lv_meter_scale_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_obj_style_transition_dsc_t):
  type
    struct_lv_obj_style_transition_dsc_t* = struct_lv_obj_style_transition_dsc_t_570426818
else:
  static :
    hint("Declaration of " & "struct_lv_obj_style_transition_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_font_glyph_dsc_t):
  type
    lv_font_glyph_dsc_t* = lv_font_glyph_dsc_t_570426492
else:
  static :
    hint("Declaration of " & "lv_font_glyph_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_style_value_t):
  type
    lv_style_value_t* = lv_style_value_t_570426560
else:
  static :
    hint("Declaration of " & "lv_style_value_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_draw_mask_radius_circle_dsc_arr_t):
  type
    internal_lv_draw_mask_radius_circle_dsc_arr_t* = internal_lv_draw_mask_radius_circle_dsc_arr_t_570426706
else:
  static :
    hint("Declaration of " & "internal_lv_draw_mask_radius_circle_dsc_arr_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_ctx_t):
  type
    lv_draw_ctx_t* = lv_draw_ctx_t_570426736
else:
  static :
    hint("Declaration of " & "lv_draw_ctx_t" &
        " already exists, not redeclaring")
when not declared(lv_group_t):
  type
    lv_group_t* = lv_group_t_570426872
else:
  static :
    hint("Declaration of " & "lv_group_t" & " already exists, not redeclaring")
when not declared(struct_lv_meter_t):
  type
    struct_lv_meter_t* = struct_lv_meter_t_570427130
else:
  static :
    hint("Declaration of " & "struct_lv_meter_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_indev_data_t):
  type
    struct_lv_indev_data_t* = struct_lv_indev_data_t_570426770
else:
  static :
    hint("Declaration of " & "struct_lv_indev_data_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_angle_param_t):
  type
    lv_draw_mask_angle_param_t* = lv_draw_mask_angle_param_t_570426700
else:
  static :
    hint("Declaration of " & "lv_draw_mask_angle_param_t" &
        " already exists, not redeclaring")
when not declared(lv_fs_drv_t):
  type
    lv_fs_drv_t* = lv_fs_drv_t_570426600
else:
  static :
    hint("Declaration of " & "lv_fs_drv_t" & " already exists, not redeclaring")
when not declared(enum_lv_draw_layer_flags_t):
  type
    enum_lv_draw_layer_flags_t* = enum_lv_draw_layer_flags_t_570426724
else:
  static :
    hint("Declaration of " & "enum_lv_draw_layer_flags_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_img_dsc_t):
  type
    struct_lv_draw_img_dsc_t* = struct_lv_draw_img_dsc_t_570426664
else:
  static :
    hint("Declaration of " & "struct_lv_draw_img_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_style_t):
  type
    struct_lv_style_t* = struct_lv_style_t_570426576
else:
  static :
    hint("Declaration of " & "struct_lv_style_t" &
        " already exists, not redeclaring")
when not declared(lv_point_t):
  type
    lv_point_t* = lv_point_t_570426470
else:
  static :
    hint("Declaration of " & "lv_point_t" & " already exists, not redeclaring")
when not declared(struct_lv_fs_file_cache_t):
  type
    struct_lv_fs_file_cache_t* = struct_lv_fs_file_cache_t_570426602
else:
  static :
    hint("Declaration of " & "struct_lv_fs_file_cache_t" &
        " already exists, not redeclaring")
when not declared(lv_fs_res_t):
  type
    lv_fs_res_t* = lv_fs_res_t_570426590
else:
  static :
    hint("Declaration of " & "lv_fs_res_t" & " already exists, not redeclaring")
when not declared(enum_lv_arc_draw_part_type_t):
  type
    enum_lv_arc_draw_part_type_t* = enum_lv_arc_draw_part_type_t_570426928
else:
  static :
    hint("Declaration of " & "enum_lv_arc_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_res_t):
  type
    lv_res_t* = lv_res_t_570426406
else:
  static :
    hint("Declaration of " & "lv_res_t" & " already exists, not redeclaring")
when not declared(lv_mem_buf_t):
  type
    lv_mem_buf_t* = lv_mem_buf_t_570426430
else:
  static :
    hint("Declaration of " & "lv_mem_buf_t" & " already exists, not redeclaring")
when not declared(struct_lv_gradient_stop_t):
  type
    struct_lv_gradient_stop_t* = struct_lv_gradient_stop_t_570426550
else:
  static :
    hint("Declaration of " & "struct_lv_gradient_stop_t" &
        " already exists, not redeclaring")
when not declared(internal_lv_draw_mask_saved_arr_t):
  type
    internal_lv_draw_mask_saved_arr_t* = internal_lv_draw_mask_saved_arr_t_570426682
else:
  static :
    hint("Declaration of " & "internal_lv_draw_mask_saved_arr_t" &
        " already exists, not redeclaring")
when not declared(lv_indev_t):
  type
    lv_indev_t* = lv_indev_t_570426786
else:
  static :
    hint("Declaration of " & "lv_indev_t" & " already exists, not redeclaring")
when not declared(lv_draw_label_dsc_t):
  type
    lv_draw_label_dsc_t* = lv_draw_label_dsc_t_570426658
else:
  static :
    hint("Declaration of " & "lv_draw_label_dsc_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_t):
  type
    lv_anim_timeline_t* = lv_anim_timeline_t_570426458
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_fs_dir_t):
  type
    struct_lv_fs_dir_t* = struct_lv_fs_dir_t_570426610
else:
  static :
    hint("Declaration of " & "struct_lv_fs_dir_t" &
        " already exists, not redeclaring")
when not declared(lv_draw_label_hint_t):
  type
    lv_draw_label_hint_t* = lv_draw_label_hint_t_570426662
else:
  static :
    hint("Declaration of " & "lv_draw_label_hint_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_bitmap_format_t):
  type
    lv_font_fmt_txt_bitmap_format_t* = lv_font_fmt_txt_bitmap_format_t_570426912
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_bitmap_format_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_dropdown_t):
  type
    struct_lv_dropdown_t* = struct_lv_dropdown_t_570427010
else:
  static :
    hint("Declaration of " & "struct_lv_dropdown_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_indev_state_t):
  type
    enum_lv_indev_state_t* = enum_lv_indev_state_t_570426766
else:
  static :
    hint("Declaration of " & "enum_lv_indev_state_t" &
        " already exists, not redeclaring")
when not declared(lv_vaformat_t):
  type
    lv_vaformat_t* = lv_vaformat_t_570426464
else:
  static :
    hint("Declaration of " & "lv_vaformat_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_indev_proc_t):
  type
    struct_lv_indev_proc_t* = struct_lv_indev_proc_t_570426778
else:
  static :
    hint("Declaration of " & "struct_lv_indev_proc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_tileview_tile_t):
  type
    struct_lv_tileview_tile_t* = struct_lv_tileview_tile_t_570427150
else:
  static :
    hint("Declaration of " & "struct_lv_tileview_tile_t" &
        " already exists, not redeclaring")
when not declared(lv_font_fmt_txt_cmap_type_t):
  type
    lv_font_fmt_txt_cmap_type_t* = lv_font_fmt_txt_cmap_type_t_570426896
else:
  static :
    hint("Declaration of " & "lv_font_fmt_txt_cmap_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_line_param_t):
  type
    struct_lv_draw_mask_line_param_t* = struct_lv_draw_mask_line_param_t_570426694
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_line_param_t" &
        " already exists, not redeclaring")
when not declared(lv_flex_align_t):
  type
    lv_flex_align_t* = lv_flex_align_t_570427038
else:
  static :
    hint("Declaration of " & "lv_flex_align_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_menu_history_t):
  type
    struct_lv_menu_history_t* = struct_lv_menu_history_t_570427104
else:
  static :
    hint("Declaration of " & "struct_lv_menu_history_t" &
        " already exists, not redeclaring")
when not declared(lv_font_t):
  type
    lv_font_t* = lv_font_t_570426496
else:
  static :
    hint("Declaration of " & "lv_font_t" & " already exists, not redeclaring")
when not declared(lv_checkbox_draw_part_type_t):
  type
    lv_checkbox_draw_part_type_t* = lv_checkbox_draw_part_type_t_570426972
else:
  static :
    hint("Declaration of " & "lv_checkbox_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_btn_draw_cb_t):
  type
    lv_btnmatrix_btn_draw_cb_t* = lv_btnmatrix_btn_draw_cb_t_570427000
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_btn_draw_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_base_dir_t):
  type
    lv_base_dir_t* = lv_base_dir_t_570426538
else:
  static :
    hint("Declaration of " & "lv_base_dir_t" &
        " already exists, not redeclaring")
when not declared(lv_text_decor_t):
  type
    lv_text_decor_t* = lv_text_decor_t_570426542
else:
  static :
    hint("Declaration of " & "lv_text_decor_t" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_open_f_t):
  type
    lv_img_decoder_open_f_t* = lv_img_decoder_open_f_t_570426620
else:
  static :
    hint("Declaration of " & "lv_img_decoder_open_f_t" &
        " already exists, not redeclaring")
when not declared(lv_style_selector_t):
  type
    lv_style_selector_t* = lv_style_selector_t_570426812
else:
  static :
    hint("Declaration of " & "lv_style_selector_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_meter_indicator_t):
  type
    struct_lv_meter_indicator_t* = struct_lv_meter_indicator_t_570427126
else:
  static :
    hint("Declaration of " & "struct_lv_meter_indicator_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_indev_type_t):
  type
    enum_lv_indev_type_t* = enum_lv_indev_type_t_570426762
else:
  static :
    hint("Declaration of " & "enum_lv_indev_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_label_hint_t):
  type
    struct_lv_draw_label_hint_t* = struct_lv_draw_label_hint_t_570426660
else:
  static :
    hint("Declaration of " & "struct_lv_draw_label_hint_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_obj_class_t):
  type
    struct_lv_obj_class_t* = struct_lv_obj_class_t_570426832
else:
  static :
    hint("Declaration of " & "struct_lv_obj_class_t" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_mode_t):
  type
    lv_colorwheel_mode_t* = lv_colorwheel_mode_t_570427158
else:
  static :
    hint("Declaration of " & "lv_colorwheel_mode_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_switch_t):
  type
    struct_lv_switch_t* = struct_lv_switch_t_570427032
else:
  static :
    hint("Declaration of " & "struct_lv_switch_t" &
        " already exists, not redeclaring")
when not declared(lv_chart_t):
  type
    lv_chart_t* = lv_chart_t_570427084
else:
  static :
    hint("Declaration of " & "lv_chart_t" & " already exists, not redeclaring")
when not declared(lv_disp_t):
  type
    lv_disp_t* = lv_disp_t_570426760
else:
  static :
    hint("Declaration of " & "lv_disp_t" & " already exists, not redeclaring")
when not declared(enum_lv_table_draw_part_type_t):
  type
    enum_lv_table_draw_part_type_t* = enum_lv_table_draw_part_type_t_570426962
else:
  static :
    hint("Declaration of " & "enum_lv_table_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_text_flag_t):
  type
    lv_text_flag_t* = lv_text_flag_t_570426532
else:
  static :
    hint("Declaration of " & "lv_text_flag_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_color_filter_dsc_t):
  type
    struct_lv_color_filter_dsc_t* = struct_lv_color_filter_dsc_t_570426524
else:
  static :
    hint("Declaration of " & "struct_lv_color_filter_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_group_t):
  type
    struct_lv_group_t* = struct_lv_group_t_570426784
else:
  static :
    hint("Declaration of " & "struct_lv_group_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_meter_draw_part_type_t):
  type
    enum_lv_meter_draw_part_type_t* = enum_lv_meter_draw_part_type_t_570427134
else:
  static :
    hint("Declaration of " & "enum_lv_meter_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_mem_monitor_t):
  type
    struct_lv_mem_monitor_t* = struct_lv_mem_monitor_t_570426424
else:
  static :
    hint("Declaration of " & "struct_lv_mem_monitor_t" &
        " already exists, not redeclaring")
when not declared(lv_meter_draw_part_type_t):
  type
    lv_meter_draw_part_type_t* = lv_meter_draw_part_type_t_570427136
else:
  static :
    hint("Declaration of " & "lv_meter_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_canvas_t):
  type
    lv_canvas_t* = lv_canvas_t_570427030
else:
  static :
    hint("Declaration of " & "lv_canvas_t" & " already exists, not redeclaring")
when not declared(lv_dropdown_t):
  type
    lv_dropdown_t* = lv_dropdown_t_570427012
else:
  static :
    hint("Declaration of " & "lv_dropdown_t" &
        " already exists, not redeclaring")
when not declared(enum_lv_obj_class_group_def_t):
  type
    enum_lv_obj_class_group_def_t* = enum_lv_obj_class_group_def_t_570426840
else:
  static :
    hint("Declaration of " & "enum_lv_obj_class_group_def_t" &
        " already exists, not redeclaring")
when not declared(union_lv_color32_t):
  type
    union_lv_color32_t* = union_lv_color32_t_570426510
else:
  static :
    hint("Declaration of " & "union_lv_color32_t" &
        " already exists, not redeclaring")
when not declared(lv_tileview_t):
  type
    lv_tileview_t* = lv_tileview_t_570427148
else:
  static :
    hint("Declaration of " & "lv_tileview_t" &
        " already exists, not redeclaring")
when not declared(lv_color_filter_dsc_t):
  type
    lv_color_filter_dsc_t* = lv_color_filter_dsc_t_570426526
else:
  static :
    hint("Declaration of " & "lv_color_filter_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_fmt_txt_kern_pair_t):
  type
    struct_lv_font_fmt_txt_kern_pair_t* = struct_lv_font_fmt_txt_kern_pair_t_570426902
else:
  static :
    hint("Declaration of " & "struct_lv_font_fmt_txt_kern_pair_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_layer_ctx_t):
  type
    struct_lv_draw_layer_ctx_t* = struct_lv_draw_layer_ctx_t_570426728
else:
  static :
    hint("Declaration of " & "struct_lv_draw_layer_ctx_t" &
        " already exists, not redeclaring")
when not declared(va_list):
  type
    va_list* = va_list_570426462
else:
  static :
    hint("Declaration of " & "va_list" & " already exists, not redeclaring")
when not declared(struct_lv_style_transition_dsc_t):
  type
    struct_lv_style_transition_dsc_t* = struct_lv_style_transition_dsc_t_570426568
else:
  static :
    hint("Declaration of " & "struct_lv_style_transition_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_roller_t):
  type
    struct_lv_roller_t* = struct_lv_roller_t_570427020
else:
  static :
    hint("Declaration of " & "struct_lv_roller_t" &
        " already exists, not redeclaring")
when not declared(lv_arc_draw_part_type_t):
  type
    lv_arc_draw_part_type_t* = lv_arc_draw_part_type_t_570426930
else:
  static :
    hint("Declaration of " & "lv_arc_draw_part_type_t" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_t):
  type
    lv_spinbox_t* = lv_spinbox_t_570427140
else:
  static :
    hint("Declaration of " & "lv_spinbox_t" & " already exists, not redeclaring")
when not declared(lv_theme_t):
  type
    lv_theme_t* = lv_theme_t_570426886
else:
  static :
    hint("Declaration of " & "lv_theme_t" & " already exists, not redeclaring")
when not declared(struct_lv_font_fmt_txt_cmap_t):
  type
    struct_lv_font_fmt_txt_cmap_t* = struct_lv_font_fmt_txt_cmap_t_570426898
else:
  static :
    hint("Declaration of " & "struct_lv_font_fmt_txt_cmap_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_rect_dsc_t):
  type
    struct_lv_draw_rect_dsc_t* = struct_lv_draw_rect_dsc_t_570426650
else:
  static :
    hint("Declaration of " & "struct_lv_draw_rect_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_bar_t):
  type
    struct_lv_bar_t* = struct_lv_bar_t_570426980
else:
  static :
    hint("Declaration of " & "struct_lv_bar_t" &
        " already exists, not redeclaring")
when not declared(lv_menu_mode_header_t):
  type
    lv_menu_mode_header_t* = lv_menu_mode_header_t_570427096
else:
  static :
    hint("Declaration of " & "lv_menu_mode_header_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_img_dsc_t):
  type
    struct_lv_img_dsc_t* = struct_lv_img_dsc_t_570426586
else:
  static :
    hint("Declaration of " & "struct_lv_img_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_font_fmt_txt_glyph_dsc_t):
  type
    struct_lv_font_fmt_txt_glyph_dsc_t* = struct_lv_font_fmt_txt_glyph_dsc_t_570426892
else:
  static :
    hint("Declaration of " & "struct_lv_font_fmt_txt_glyph_dsc_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_slider_t):
  type
    struct_lv_slider_t* = struct_lv_slider_t_570426990
else:
  static :
    hint("Declaration of " & "struct_lv_slider_t" &
        " already exists, not redeclaring")
when not declared(lv_animimg_part_t):
  type
    lv_animimg_part_t* = lv_animimg_part_t_570427054
else:
  static :
    hint("Declaration of " & "lv_animimg_part_t" &
        " already exists, not redeclaring")
when not declared(lv_menu_t):
  type
    lv_menu_t* = lv_menu_t_570427110
else:
  static :
    hint("Declaration of " & "lv_menu_t" & " already exists, not redeclaring")
when not declared(enum_lv_flex_flow_t):
  type
    enum_lv_flex_flow_t* = enum_lv_flex_flow_t_570427040
else:
  static :
    hint("Declaration of " & "enum_lv_flex_flow_t" &
        " already exists, not redeclaring")
when not declared(lv_mem_monitor_t):
  type
    lv_mem_monitor_t* = lv_mem_monitor_t_570426426
else:
  static :
    hint("Declaration of " & "lv_mem_monitor_t" &
        " already exists, not redeclaring")
when not declared(lv_key_t):
  type
    lv_key_t* = lv_key_t_570426866
else:
  static :
    hint("Declaration of " & "lv_key_t" & " already exists, not redeclaring")
when not declared(lv_style_const_prop_t):
  type
    lv_style_const_prop_t* = lv_style_const_prop_t_570426574
else:
  static :
    hint("Declaration of " & "lv_style_const_prop_t" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_info_f_t):
  type
    lv_img_decoder_info_f_t* = lv_img_decoder_info_f_t_570426616
else:
  static :
    hint("Declaration of " & "lv_img_decoder_info_f_t" &
        " already exists, not redeclaring")
when not declared(lv_group_refocus_policy_t):
  type
    lv_group_refocus_policy_t* = lv_group_refocus_policy_t_570426876
else:
  static :
    hint("Declaration of " & "lv_group_refocus_policy_t" &
        " already exists, not redeclaring")
when not declared(lv_anim_deleted_cb_t):
  type
    lv_anim_deleted_cb_t* = lv_anim_deleted_cb_t_570426454
else:
  static :
    hint("Declaration of " & "lv_anim_deleted_cb_t" &
        " already exists, not redeclaring")
when not declared(lv_textarea_t):
  type
    lv_textarea_t* = lv_textarea_t_570427026
else:
  static :
    hint("Declaration of " & "lv_textarea_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_spangroup_t):
  type
    struct_lv_spangroup_t* = struct_lv_spangroup_t_570427188
else:
  static :
    hint("Declaration of " & "struct_lv_spangroup_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_draw_mask_polygon_param_t):
  type
    struct_lv_draw_mask_polygon_param_t* = struct_lv_draw_mask_polygon_param_t_570426720
else:
  static :
    hint("Declaration of " & "struct_lv_draw_mask_polygon_param_t" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_ctrl_t):
  type
    lv_btnmatrix_ctrl_t* = lv_btnmatrix_ctrl_t_570426998
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_ctrl_t" &
        " already exists, not redeclaring")
when not declared(struct_lv_keyboard_t):
  type
    struct_lv_keyboard_t* = struct_lv_keyboard_t_570427092
else:
  static :
    hint("Declaration of " & "struct_lv_keyboard_t" &
        " already exists, not redeclaring")
when not declared(LVGL_VERSION_MAJOR):
  when 8 is static:
    const
      LVGL_VERSION_MAJOR* = 8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:16:9
  else:
    let LVGL_VERSION_MAJOR* = 8 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:16:9
else:
  static :
    hint("Declaration of " & "LVGL_VERSION_MAJOR" &
        " already exists, not redeclaring")
when not declared(LVGL_VERSION_MINOR):
  when 3 is static:
    const
      LVGL_VERSION_MINOR* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:17:9
  else:
    let LVGL_VERSION_MINOR* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:17:9
else:
  static :
    hint("Declaration of " & "LVGL_VERSION_MINOR" &
        " already exists, not redeclaring")
when not declared(LVGL_VERSION_PATCH):
  when 11 is static:
    const
      LVGL_VERSION_PATCH* = 11 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:18:9
  else:
    let LVGL_VERSION_PATCH* = 11 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:18:9
else:
  static :
    hint("Declaration of " & "LVGL_VERSION_PATCH" &
        " already exists, not redeclaring")
when not declared(LVGL_VERSION_INFO):
  when "" is static:
    const
      LVGL_VERSION_INFO* = "" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:19:9
  else:
    let LVGL_VERSION_INFO* = "" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/lvgl.h:19:9
else:
  static :
    hint("Declaration of " & "LVGL_VERSION_INFO" &
        " already exists, not redeclaring")
when not declared(LV_COLOR_DEPTH):
  when 16 is static:
    const
      LV_COLOR_DEPTH* = 16   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:27:9
  else:
    let LV_COLOR_DEPTH* = 16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:27:9
else:
  static :
    hint("Declaration of " & "LV_COLOR_DEPTH" &
        " already exists, not redeclaring")
when not declared(LV_COLOR_16_SWAP):
  when 1 is static:
    const
      LV_COLOR_16_SWAP* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:30:9
  else:
    let LV_COLOR_16_SWAP* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:30:9
else:
  static :
    hint("Declaration of " & "LV_COLOR_16_SWAP" &
        " already exists, not redeclaring")
when not declared(LV_COLOR_SCREEN_TRANSP):
  when 0 is static:
    const
      LV_COLOR_SCREEN_TRANSP* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:35:9
  else:
    let LV_COLOR_SCREEN_TRANSP* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:35:9
else:
  static :
    hint("Declaration of " & "LV_COLOR_SCREEN_TRANSP" &
        " already exists, not redeclaring")
when not declared(LV_COLOR_MIX_ROUND_OFS):
  when 0 is static:
    const
      LV_COLOR_MIX_ROUND_OFS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:39:9
  else:
    let LV_COLOR_MIX_ROUND_OFS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:39:9
else:
  static :
    hint("Declaration of " & "LV_COLOR_MIX_ROUND_OFS" &
        " already exists, not redeclaring")
when not declared(LV_MEM_CUSTOM):
  when 0 is static:
    const
      LV_MEM_CUSTOM* = 0     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:49:9
  else:
    let LV_MEM_CUSTOM* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:49:9
else:
  static :
    hint("Declaration of " & "LV_MEM_CUSTOM" &
        " already exists, not redeclaring")
when not declared(LV_MEM_ADR):
  when 0 is static:
    const
      LV_MEM_ADR* = 0        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:55:13
  else:
    let LV_MEM_ADR* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:55:13
else:
  static :
    hint("Declaration of " & "LV_MEM_ADR" & " already exists, not redeclaring")
when not declared(LV_MEM_BUF_MAX_NUM):
  when 16 is static:
    const
      LV_MEM_BUF_MAX_NUM* = 16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:71:9
  else:
    let LV_MEM_BUF_MAX_NUM* = 16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:71:9
else:
  static :
    hint("Declaration of " & "LV_MEM_BUF_MAX_NUM" &
        " already exists, not redeclaring")
when not declared(LV_MEMCPY_MEMSET_STD):
  when 0 is static:
    const
      LV_MEMCPY_MEMSET_STD* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:74:9
  else:
    let LV_MEMCPY_MEMSET_STD* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:74:9
else:
  static :
    hint("Declaration of " & "LV_MEMCPY_MEMSET_STD" &
        " already exists, not redeclaring")
when not declared(LV_DISP_DEF_REFR_PERIOD):
  when 30 is static:
    const
      LV_DISP_DEF_REFR_PERIOD* = 30 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:81:9
  else:
    let LV_DISP_DEF_REFR_PERIOD* = 30 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:81:9
else:
  static :
    hint("Declaration of " & "LV_DISP_DEF_REFR_PERIOD" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_READ_PERIOD):
  when 30 is static:
    const
      LV_INDEV_DEF_READ_PERIOD* = 30 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:84:9
  else:
    let LV_INDEV_DEF_READ_PERIOD* = 30 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:84:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_READ_PERIOD" &
        " already exists, not redeclaring")
when not declared(LV_TICK_CUSTOM):
  when 0 is static:
    const
      LV_TICK_CUSTOM* = 0    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:88:9
  else:
    let LV_TICK_CUSTOM* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:88:9
else:
  static :
    hint("Declaration of " & "LV_TICK_CUSTOM" &
        " already exists, not redeclaring")
when not declared(LV_DPI_DEF):
  when 130 is static:
    const
      LV_DPI_DEF* = 130      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:99:9
  else:
    let LV_DPI_DEF* = 130    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:99:9
else:
  static :
    hint("Declaration of " & "LV_DPI_DEF" & " already exists, not redeclaring")
when not declared(LV_DRAW_COMPLEX):
  when 1 is static:
    const
      LV_DRAW_COMPLEX* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:111:9
  else:
    let LV_DRAW_COMPLEX* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:111:9
else:
  static :
    hint("Declaration of " & "LV_DRAW_COMPLEX" &
        " already exists, not redeclaring")
when not declared(LV_SHADOW_CACHE_SIZE):
  when 0 is static:
    const
      LV_SHADOW_CACHE_SIZE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:117:13
  else:
    let LV_SHADOW_CACHE_SIZE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:117:13
else:
  static :
    hint("Declaration of " & "LV_SHADOW_CACHE_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_CIRCLE_CACHE_SIZE):
  when 4 is static:
    const
      LV_CIRCLE_CACHE_SIZE* = 4 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:123:13
  else:
    let LV_CIRCLE_CACHE_SIZE* = 4 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:123:13
else:
  static :
    hint("Declaration of " & "LV_CIRCLE_CACHE_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_IMG_CACHE_DEF_SIZE):
  when 0 is static:
    const
      LV_IMG_CACHE_DEF_SIZE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:147:9
  else:
    let LV_IMG_CACHE_DEF_SIZE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:147:9
else:
  static :
    hint("Declaration of " & "LV_IMG_CACHE_DEF_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_GRADIENT_MAX_STOPS):
  when 2 is static:
    const
      LV_GRADIENT_MAX_STOPS* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:151:9
  else:
    let LV_GRADIENT_MAX_STOPS* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:151:9
else:
  static :
    hint("Declaration of " & "LV_GRADIENT_MAX_STOPS" &
        " already exists, not redeclaring")
when not declared(LV_GRAD_CACHE_DEF_SIZE):
  when 0 is static:
    const
      LV_GRAD_CACHE_DEF_SIZE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:158:9
  else:
    let LV_GRAD_CACHE_DEF_SIZE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:158:9
else:
  static :
    hint("Declaration of " & "LV_GRAD_CACHE_DEF_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_DITHER_GRADIENT):
  when 0 is static:
    const
      LV_DITHER_GRADIENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:163:9
  else:
    let LV_DITHER_GRADIENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:163:9
else:
  static :
    hint("Declaration of " & "LV_DITHER_GRADIENT" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_ARM2D):
  when 0 is static:
    const
      LV_USE_GPU_ARM2D* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:180:9
  else:
    let LV_USE_GPU_ARM2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:180:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_ARM2D" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_STM32_DMA2D):
  when 0 is static:
    const
      LV_USE_GPU_STM32_DMA2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:183:9
  else:
    let LV_USE_GPU_STM32_DMA2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:183:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_STM32_DMA2D" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_RA6M3_G2D):
  when 0 is static:
    const
      LV_USE_GPU_RA6M3_G2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:191:9
  else:
    let LV_USE_GPU_RA6M3_G2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:191:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_RA6M3_G2D" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_SWM341_DMA2D):
  when 0 is static:
    const
      LV_USE_GPU_SWM341_DMA2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:199:9
  else:
    let LV_USE_GPU_SWM341_DMA2D* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:199:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_SWM341_DMA2D" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_NXP_PXP):
  when 0 is static:
    const
      LV_USE_GPU_NXP_PXP* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:205:9
  else:
    let LV_USE_GPU_NXP_PXP* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:205:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_NXP_PXP" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_NXP_VG_LITE):
  when 0 is static:
    const
      LV_USE_GPU_NXP_VG_LITE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:216:9
  else:
    let LV_USE_GPU_NXP_VG_LITE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:216:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_NXP_VG_LITE" &
        " already exists, not redeclaring")
when not declared(LV_USE_GPU_SDL):
  when 0 is static:
    const
      LV_USE_GPU_SDL* = 0    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:219:9
  else:
    let LV_USE_GPU_SDL* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:219:9
else:
  static :
    hint("Declaration of " & "LV_USE_GPU_SDL" &
        " already exists, not redeclaring")
when not declared(LV_USE_LOG):
  when 0 is static:
    const
      LV_USE_LOG* = 0        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:233:9
  else:
    let LV_USE_LOG* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:233:9
else:
  static :
    hint("Declaration of " & "LV_USE_LOG" & " already exists, not redeclaring")
when not declared(LV_USE_ASSERT_NULL):
  when 1 is static:
    const
      LV_USE_ASSERT_NULL* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:267:9
  else:
    let LV_USE_ASSERT_NULL* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:267:9
else:
  static :
    hint("Declaration of " & "LV_USE_ASSERT_NULL" &
        " already exists, not redeclaring")
when not declared(LV_USE_ASSERT_MALLOC):
  when 1 is static:
    const
      LV_USE_ASSERT_MALLOC* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:268:9
  else:
    let LV_USE_ASSERT_MALLOC* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:268:9
else:
  static :
    hint("Declaration of " & "LV_USE_ASSERT_MALLOC" &
        " already exists, not redeclaring")
when not declared(LV_USE_ASSERT_STYLE):
  when 0 is static:
    const
      LV_USE_ASSERT_STYLE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:269:9
  else:
    let LV_USE_ASSERT_STYLE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:269:9
else:
  static :
    hint("Declaration of " & "LV_USE_ASSERT_STYLE" &
        " already exists, not redeclaring")
when not declared(LV_USE_ASSERT_MEM_INTEGRITY):
  when 0 is static:
    const
      LV_USE_ASSERT_MEM_INTEGRITY* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:270:9
  else:
    let LV_USE_ASSERT_MEM_INTEGRITY* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:270:9
else:
  static :
    hint("Declaration of " & "LV_USE_ASSERT_MEM_INTEGRITY" &
        " already exists, not redeclaring")
when not declared(LV_USE_ASSERT_OBJ):
  when 0 is static:
    const
      LV_USE_ASSERT_OBJ* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:271:9
  else:
    let LV_USE_ASSERT_OBJ* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:271:9
else:
  static :
    hint("Declaration of " & "LV_USE_ASSERT_OBJ" &
        " already exists, not redeclaring")
when not declared(LV_USE_PERF_MONITOR):
  when 0 is static:
    const
      LV_USE_PERF_MONITOR* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:282:9
  else:
    let LV_USE_PERF_MONITOR* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:282:9
else:
  static :
    hint("Declaration of " & "LV_USE_PERF_MONITOR" &
        " already exists, not redeclaring")
when not declared(LV_USE_MEM_MONITOR):
  when 0 is static:
    const
      LV_USE_MEM_MONITOR* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:289:9
  else:
    let LV_USE_MEM_MONITOR* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:289:9
else:
  static :
    hint("Declaration of " & "LV_USE_MEM_MONITOR" &
        " already exists, not redeclaring")
when not declared(LV_USE_REFR_DEBUG):
  when 0 is static:
    const
      LV_USE_REFR_DEBUG* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:295:9
  else:
    let LV_USE_REFR_DEBUG* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:295:9
else:
  static :
    hint("Declaration of " & "LV_USE_REFR_DEBUG" &
        " already exists, not redeclaring")
when not declared(LV_SPRINTF_CUSTOM):
  when 0 is static:
    const
      LV_SPRINTF_CUSTOM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:298:9
  else:
    let LV_SPRINTF_CUSTOM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:298:9
else:
  static :
    hint("Declaration of " & "LV_SPRINTF_CUSTOM" &
        " already exists, not redeclaring")
when not declared(LV_SPRINTF_USE_FLOAT):
  when 0 is static:
    const
      LV_SPRINTF_USE_FLOAT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:304:13
  else:
    let LV_SPRINTF_USE_FLOAT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:304:13
else:
  static :
    hint("Declaration of " & "LV_SPRINTF_USE_FLOAT" &
        " already exists, not redeclaring")
when not declared(LV_USE_USER_DATA):
  when 1 is static:
    const
      LV_USE_USER_DATA* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:307:9
  else:
    let LV_USE_USER_DATA* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:307:9
else:
  static :
    hint("Declaration of " & "LV_USE_USER_DATA" &
        " already exists, not redeclaring")
when not declared(LV_ENABLE_GC):
  when 0 is static:
    const
      LV_ENABLE_GC* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:311:9
  else:
    let LV_ENABLE_GC* = 0    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:311:9
else:
  static :
    hint("Declaration of " & "LV_ENABLE_GC" & " already exists, not redeclaring")
when not declared(LV_BIG_ENDIAN_SYSTEM):
  when 0 is static:
    const
      LV_BIG_ENDIAN_SYSTEM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:321:9
  else:
    let LV_BIG_ENDIAN_SYSTEM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:321:9
else:
  static :
    hint("Declaration of " & "LV_BIG_ENDIAN_SYSTEM" &
        " already exists, not redeclaring")
when not declared(LV_ATTRIBUTE_MEM_ALIGN_SIZE):
  when 1 is static:
    const
      LV_ATTRIBUTE_MEM_ALIGN_SIZE* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:333:9
  else:
    let LV_ATTRIBUTE_MEM_ALIGN_SIZE* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:333:9
else:
  static :
    hint("Declaration of " & "LV_ATTRIBUTE_MEM_ALIGN_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_USE_LARGE_COORD):
  when 0 is static:
    const
      LV_USE_LARGE_COORD* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:356:9
  else:
    let LV_USE_LARGE_COORD* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:356:9
else:
  static :
    hint("Declaration of " & "LV_USE_LARGE_COORD" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_8):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_8* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:364:9
  else:
    let LV_FONT_MONTSERRAT_8* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:364:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_8" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_10):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_10* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:365:9
  else:
    let LV_FONT_MONTSERRAT_10* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:365:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_10" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_12):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_12* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:366:9
  else:
    let LV_FONT_MONTSERRAT_12* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:366:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_12" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_14):
  when 1 is static:
    const
      LV_FONT_MONTSERRAT_14* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:367:9
  else:
    let LV_FONT_MONTSERRAT_14* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:367:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_14" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_16):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_16* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:368:9
  else:
    let LV_FONT_MONTSERRAT_16* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:368:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_16" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_18):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_18* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:369:9
  else:
    let LV_FONT_MONTSERRAT_18* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:369:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_18" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_20):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_20* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:370:9
  else:
    let LV_FONT_MONTSERRAT_20* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:370:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_20" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_22):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_22* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:371:9
  else:
    let LV_FONT_MONTSERRAT_22* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:371:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_22" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_24):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_24* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:372:9
  else:
    let LV_FONT_MONTSERRAT_24* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:372:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_24" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_26):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_26* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:373:9
  else:
    let LV_FONT_MONTSERRAT_26* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:373:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_26" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_28):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_28* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:374:9
  else:
    let LV_FONT_MONTSERRAT_28* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:374:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_28" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_30):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_30* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:375:9
  else:
    let LV_FONT_MONTSERRAT_30* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:375:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_30" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_32):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_32* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:376:9
  else:
    let LV_FONT_MONTSERRAT_32* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:376:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_32" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_34):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_34* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:377:9
  else:
    let LV_FONT_MONTSERRAT_34* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:377:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_34" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_36):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_36* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:378:9
  else:
    let LV_FONT_MONTSERRAT_36* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:378:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_36" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_38):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_38* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:379:9
  else:
    let LV_FONT_MONTSERRAT_38* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:379:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_38" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_40):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_40* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:380:9
  else:
    let LV_FONT_MONTSERRAT_40* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:380:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_40" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_42):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_42* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:381:9
  else:
    let LV_FONT_MONTSERRAT_42* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:381:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_42" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_44):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_44* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:382:9
  else:
    let LV_FONT_MONTSERRAT_44* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:382:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_44" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_46):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_46* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:383:9
  else:
    let LV_FONT_MONTSERRAT_46* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:383:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_46" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_48):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_48* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:384:9
  else:
    let LV_FONT_MONTSERRAT_48* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:384:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_48" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_12_SUBPX):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_12_SUBPX* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:387:9
  else:
    let LV_FONT_MONTSERRAT_12_SUBPX* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:387:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_12_SUBPX" &
        " already exists, not redeclaring")
when not declared(LV_FONT_MONTSERRAT_28_COMPRESSED):
  when 0 is static:
    const
      LV_FONT_MONTSERRAT_28_COMPRESSED* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:388:9
  else:
    let LV_FONT_MONTSERRAT_28_COMPRESSED* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:388:9
else:
  static :
    hint("Declaration of " & "LV_FONT_MONTSERRAT_28_COMPRESSED" &
        " already exists, not redeclaring")
when not declared(LV_FONT_DEJAVU_16_PERSIAN_HEBREW):
  when 0 is static:
    const
      LV_FONT_DEJAVU_16_PERSIAN_HEBREW* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:389:9
  else:
    let LV_FONT_DEJAVU_16_PERSIAN_HEBREW* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:389:9
else:
  static :
    hint("Declaration of " & "LV_FONT_DEJAVU_16_PERSIAN_HEBREW" &
        " already exists, not redeclaring")
when not declared(LV_FONT_SIMSUN_16_CJK):
  when 0 is static:
    const
      LV_FONT_SIMSUN_16_CJK* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:390:9
  else:
    let LV_FONT_SIMSUN_16_CJK* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:390:9
else:
  static :
    hint("Declaration of " & "LV_FONT_SIMSUN_16_CJK" &
        " already exists, not redeclaring")
when not declared(LV_FONT_UNSCII_8):
  when 0 is static:
    const
      LV_FONT_UNSCII_8* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:393:9
  else:
    let LV_FONT_UNSCII_8* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:393:9
else:
  static :
    hint("Declaration of " & "LV_FONT_UNSCII_8" &
        " already exists, not redeclaring")
when not declared(LV_FONT_UNSCII_16):
  when 0 is static:
    const
      LV_FONT_UNSCII_16* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:394:9
  else:
    let LV_FONT_UNSCII_16* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:394:9
else:
  static :
    hint("Declaration of " & "LV_FONT_UNSCII_16" &
        " already exists, not redeclaring")
when not declared(LV_FONT_FMT_TXT_LARGE):
  when 0 is static:
    const
      LV_FONT_FMT_TXT_LARGE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:407:9
  else:
    let LV_FONT_FMT_TXT_LARGE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:407:9
else:
  static :
    hint("Declaration of " & "LV_FONT_FMT_TXT_LARGE" &
        " already exists, not redeclaring")
when not declared(LV_USE_FONT_COMPRESSED):
  when 0 is static:
    const
      LV_USE_FONT_COMPRESSED* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:410:9
  else:
    let LV_USE_FONT_COMPRESSED* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:410:9
else:
  static :
    hint("Declaration of " & "LV_USE_FONT_COMPRESSED" &
        " already exists, not redeclaring")
when not declared(LV_USE_FONT_SUBPX):
  when 0 is static:
    const
      LV_USE_FONT_SUBPX* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:413:9
  else:
    let LV_USE_FONT_SUBPX* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:413:9
else:
  static :
    hint("Declaration of " & "LV_USE_FONT_SUBPX" &
        " already exists, not redeclaring")
when not declared(LV_USE_FONT_PLACEHOLDER):
  when 1 is static:
    const
      LV_USE_FONT_PLACEHOLDER* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:420:9
  else:
    let LV_USE_FONT_PLACEHOLDER* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:420:9
else:
  static :
    hint("Declaration of " & "LV_USE_FONT_PLACEHOLDER" &
        " already exists, not redeclaring")
when not declared(LV_TXT_ENC_UTF8):
  when 1 is static:
    const
      LV_TXT_ENC_UTF8* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:32:9
  else:
    let LV_TXT_ENC_UTF8* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:32:9
else:
  static :
    hint("Declaration of " & "LV_TXT_ENC_UTF8" &
        " already exists, not redeclaring")
when not declared(LV_TXT_BREAK_CHARS):
  when " ,.;:-_" is static:
    const
      LV_TXT_BREAK_CHARS* = " ,.;:-_" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:435:9
  else:
    let LV_TXT_BREAK_CHARS* = " ,.;:-_" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:435:9
else:
  static :
    hint("Declaration of " & "LV_TXT_BREAK_CHARS" &
        " already exists, not redeclaring")
when not declared(LV_TXT_LINE_BREAK_LONG_LEN):
  when 0 is static:
    const
      LV_TXT_LINE_BREAK_LONG_LEN* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:439:9
  else:
    let LV_TXT_LINE_BREAK_LONG_LEN* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:439:9
else:
  static :
    hint("Declaration of " & "LV_TXT_LINE_BREAK_LONG_LEN" &
        " already exists, not redeclaring")
when not declared(LV_TXT_LINE_BREAK_LONG_PRE_MIN_LEN):
  when 3 is static:
    const
      LV_TXT_LINE_BREAK_LONG_PRE_MIN_LEN* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:443:9
  else:
    let LV_TXT_LINE_BREAK_LONG_PRE_MIN_LEN* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:443:9
else:
  static :
    hint("Declaration of " & "LV_TXT_LINE_BREAK_LONG_PRE_MIN_LEN" &
        " already exists, not redeclaring")
when not declared(LV_TXT_LINE_BREAK_LONG_POST_MIN_LEN):
  when 3 is static:
    const
      LV_TXT_LINE_BREAK_LONG_POST_MIN_LEN* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:447:9
  else:
    let LV_TXT_LINE_BREAK_LONG_POST_MIN_LEN* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:447:9
else:
  static :
    hint("Declaration of " & "LV_TXT_LINE_BREAK_LONG_POST_MIN_LEN" &
        " already exists, not redeclaring")
when not declared(LV_TXT_COLOR_CMD):
  when "#" is static:
    const
      LV_TXT_COLOR_CMD* = "#" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:450:9
  else:
    let LV_TXT_COLOR_CMD* = "#" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:450:9
else:
  static :
    hint("Declaration of " & "LV_TXT_COLOR_CMD" &
        " already exists, not redeclaring")
when not declared(LV_USE_BIDI):
  when 0 is static:
    const
      LV_USE_BIDI* = 0       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:455:9
  else:
    let LV_USE_BIDI* = 0     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:455:9
else:
  static :
    hint("Declaration of " & "LV_USE_BIDI" & " already exists, not redeclaring")
when not declared(LV_USE_ARABIC_PERSIAN_CHARS):
  when 0 is static:
    const
      LV_USE_ARABIC_PERSIAN_CHARS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:466:9
  else:
    let LV_USE_ARABIC_PERSIAN_CHARS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:466:9
else:
  static :
    hint("Declaration of " & "LV_USE_ARABIC_PERSIAN_CHARS" &
        " already exists, not redeclaring")
when not declared(LV_USE_ARC):
  when 1 is static:
    const
      LV_USE_ARC* = 1        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:474:9
  else:
    let LV_USE_ARC* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:474:9
else:
  static :
    hint("Declaration of " & "LV_USE_ARC" & " already exists, not redeclaring")
when not declared(LV_USE_BAR):
  when 1 is static:
    const
      LV_USE_BAR* = 1        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:476:9
  else:
    let LV_USE_BAR* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:476:9
else:
  static :
    hint("Declaration of " & "LV_USE_BAR" & " already exists, not redeclaring")
when not declared(LV_USE_BTN):
  when 1 is static:
    const
      LV_USE_BTN* = 1        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:478:9
  else:
    let LV_USE_BTN* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:478:9
else:
  static :
    hint("Declaration of " & "LV_USE_BTN" & " already exists, not redeclaring")
when not declared(LV_USE_BTNMATRIX):
  when 1 is static:
    const
      LV_USE_BTNMATRIX* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:480:9
  else:
    let LV_USE_BTNMATRIX* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:480:9
else:
  static :
    hint("Declaration of " & "LV_USE_BTNMATRIX" &
        " already exists, not redeclaring")
when not declared(LV_USE_CANVAS):
  when 1 is static:
    const
      LV_USE_CANVAS* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:482:9
  else:
    let LV_USE_CANVAS* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:482:9
else:
  static :
    hint("Declaration of " & "LV_USE_CANVAS" &
        " already exists, not redeclaring")
when not declared(LV_USE_CHECKBOX):
  when 1 is static:
    const
      LV_USE_CHECKBOX* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:484:9
  else:
    let LV_USE_CHECKBOX* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:484:9
else:
  static :
    hint("Declaration of " & "LV_USE_CHECKBOX" &
        " already exists, not redeclaring")
when not declared(LV_USE_DROPDOWN):
  when 1 is static:
    const
      LV_USE_DROPDOWN* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:486:9
  else:
    let LV_USE_DROPDOWN* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:486:9
else:
  static :
    hint("Declaration of " & "LV_USE_DROPDOWN" &
        " already exists, not redeclaring")
when not declared(LV_USE_IMG):
  when 1 is static:
    const
      LV_USE_IMG* = 1        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:488:9
  else:
    let LV_USE_IMG* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:488:9
else:
  static :
    hint("Declaration of " & "LV_USE_IMG" & " already exists, not redeclaring")
when not declared(LV_USE_LABEL):
  when 1 is static:
    const
      LV_USE_LABEL* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:490:9
  else:
    let LV_USE_LABEL* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:490:9
else:
  static :
    hint("Declaration of " & "LV_USE_LABEL" & " already exists, not redeclaring")
when not declared(LV_LABEL_TEXT_SELECTION):
  when 1 is static:
    const
      LV_LABEL_TEXT_SELECTION* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:492:13
  else:
    let LV_LABEL_TEXT_SELECTION* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:492:13
else:
  static :
    hint("Declaration of " & "LV_LABEL_TEXT_SELECTION" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_LONG_TXT_HINT):
  when 1 is static:
    const
      LV_LABEL_LONG_TXT_HINT* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:493:13
  else:
    let LV_LABEL_LONG_TXT_HINT* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:493:13
else:
  static :
    hint("Declaration of " & "LV_LABEL_LONG_TXT_HINT" &
        " already exists, not redeclaring")
when not declared(LV_USE_LINE):
  when 1 is static:
    const
      LV_USE_LINE* = 1       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:496:9
  else:
    let LV_USE_LINE* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:496:9
else:
  static :
    hint("Declaration of " & "LV_USE_LINE" & " already exists, not redeclaring")
when not declared(LV_USE_ROLLER):
  when 1 is static:
    const
      LV_USE_ROLLER* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:498:9
  else:
    let LV_USE_ROLLER* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:498:9
else:
  static :
    hint("Declaration of " & "LV_USE_ROLLER" &
        " already exists, not redeclaring")
when not declared(LV_ROLLER_INF_PAGES):
  when 7 is static:
    const
      LV_ROLLER_INF_PAGES* = 7 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:500:13
  else:
    let LV_ROLLER_INF_PAGES* = 7 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:500:13
else:
  static :
    hint("Declaration of " & "LV_ROLLER_INF_PAGES" &
        " already exists, not redeclaring")
when not declared(LV_USE_SLIDER):
  when 1 is static:
    const
      LV_USE_SLIDER* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:503:9
  else:
    let LV_USE_SLIDER* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:503:9
else:
  static :
    hint("Declaration of " & "LV_USE_SLIDER" &
        " already exists, not redeclaring")
when not declared(LV_USE_SWITCH):
  when 1 is static:
    const
      LV_USE_SWITCH* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:505:9
  else:
    let LV_USE_SWITCH* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:505:9
else:
  static :
    hint("Declaration of " & "LV_USE_SWITCH" &
        " already exists, not redeclaring")
when not declared(LV_USE_TEXTAREA):
  when 1 is static:
    const
      LV_USE_TEXTAREA* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:507:9
  else:
    let LV_USE_TEXTAREA* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:507:9
else:
  static :
    hint("Declaration of " & "LV_USE_TEXTAREA" &
        " already exists, not redeclaring")
when not declared(LV_TEXTAREA_DEF_PWD_SHOW_TIME):
  when 1500 is static:
    const
      LV_TEXTAREA_DEF_PWD_SHOW_TIME* = 1500 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:509:13
  else:
    let LV_TEXTAREA_DEF_PWD_SHOW_TIME* = 1500 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:509:13
else:
  static :
    hint("Declaration of " & "LV_TEXTAREA_DEF_PWD_SHOW_TIME" &
        " already exists, not redeclaring")
when not declared(LV_USE_TABLE):
  when 1 is static:
    const
      LV_USE_TABLE* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:512:9
  else:
    let LV_USE_TABLE* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:512:9
else:
  static :
    hint("Declaration of " & "LV_USE_TABLE" & " already exists, not redeclaring")
when not declared(LV_USE_ANIMIMG):
  when 1 is static:
    const
      LV_USE_ANIMIMG* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:521:9
  else:
    let LV_USE_ANIMIMG* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:521:9
else:
  static :
    hint("Declaration of " & "LV_USE_ANIMIMG" &
        " already exists, not redeclaring")
when not declared(LV_USE_CALENDAR):
  when 1 is static:
    const
      LV_USE_CALENDAR* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:523:9
  else:
    let LV_USE_CALENDAR* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:523:9
else:
  static :
    hint("Declaration of " & "LV_USE_CALENDAR" &
        " already exists, not redeclaring")
when not declared(LV_CALENDAR_WEEK_STARTS_MONDAY):
  when 0 is static:
    const
      LV_CALENDAR_WEEK_STARTS_MONDAY* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:525:13
  else:
    let LV_CALENDAR_WEEK_STARTS_MONDAY* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:525:13
else:
  static :
    hint("Declaration of " & "LV_CALENDAR_WEEK_STARTS_MONDAY" &
        " already exists, not redeclaring")
when not declared(LV_USE_CALENDAR_HEADER_ARROW):
  when 1 is static:
    const
      LV_USE_CALENDAR_HEADER_ARROW* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:533:13
  else:
    let LV_USE_CALENDAR_HEADER_ARROW* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:533:13
else:
  static :
    hint("Declaration of " & "LV_USE_CALENDAR_HEADER_ARROW" &
        " already exists, not redeclaring")
when not declared(LV_USE_CALENDAR_HEADER_DROPDOWN):
  when 1 is static:
    const
      LV_USE_CALENDAR_HEADER_DROPDOWN* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:534:13
  else:
    let LV_USE_CALENDAR_HEADER_DROPDOWN* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:534:13
else:
  static :
    hint("Declaration of " & "LV_USE_CALENDAR_HEADER_DROPDOWN" &
        " already exists, not redeclaring")
when not declared(LV_USE_CHART):
  when 1 is static:
    const
      LV_USE_CHART* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:537:9
  else:
    let LV_USE_CHART* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:537:9
else:
  static :
    hint("Declaration of " & "LV_USE_CHART" & " already exists, not redeclaring")
when not declared(LV_USE_COLORWHEEL):
  when 1 is static:
    const
      LV_USE_COLORWHEEL* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:539:9
  else:
    let LV_USE_COLORWHEEL* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:539:9
else:
  static :
    hint("Declaration of " & "LV_USE_COLORWHEEL" &
        " already exists, not redeclaring")
when not declared(LV_USE_IMGBTN):
  when 1 is static:
    const
      LV_USE_IMGBTN* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:541:9
  else:
    let LV_USE_IMGBTN* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:541:9
else:
  static :
    hint("Declaration of " & "LV_USE_IMGBTN" &
        " already exists, not redeclaring")
when not declared(LV_USE_KEYBOARD):
  when 1 is static:
    const
      LV_USE_KEYBOARD* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:543:9
  else:
    let LV_USE_KEYBOARD* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:543:9
else:
  static :
    hint("Declaration of " & "LV_USE_KEYBOARD" &
        " already exists, not redeclaring")
when not declared(LV_USE_LED):
  when 1 is static:
    const
      LV_USE_LED* = 1        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:545:9
  else:
    let LV_USE_LED* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:545:9
else:
  static :
    hint("Declaration of " & "LV_USE_LED" & " already exists, not redeclaring")
when not declared(LV_USE_LIST):
  when 1 is static:
    const
      LV_USE_LIST* = 1       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:547:9
  else:
    let LV_USE_LIST* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:547:9
else:
  static :
    hint("Declaration of " & "LV_USE_LIST" & " already exists, not redeclaring")
when not declared(LV_USE_MENU):
  when 1 is static:
    const
      LV_USE_MENU* = 1       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:549:9
  else:
    let LV_USE_MENU* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:549:9
else:
  static :
    hint("Declaration of " & "LV_USE_MENU" & " already exists, not redeclaring")
when not declared(LV_USE_METER):
  when 1 is static:
    const
      LV_USE_METER* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:551:9
  else:
    let LV_USE_METER* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:551:9
else:
  static :
    hint("Declaration of " & "LV_USE_METER" & " already exists, not redeclaring")
when not declared(LV_USE_MSGBOX):
  when 1 is static:
    const
      LV_USE_MSGBOX* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:553:9
  else:
    let LV_USE_MSGBOX* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:553:9
else:
  static :
    hint("Declaration of " & "LV_USE_MSGBOX" &
        " already exists, not redeclaring")
when not declared(LV_USE_SPAN):
  when 1 is static:
    const
      LV_USE_SPAN* = 1       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:555:9
  else:
    let LV_USE_SPAN* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:555:9
else:
  static :
    hint("Declaration of " & "LV_USE_SPAN" & " already exists, not redeclaring")
when not declared(LV_SPAN_SNIPPET_STACK_SIZE):
  when 64 is static:
    const
      LV_SPAN_SNIPPET_STACK_SIZE* = 64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:558:13
  else:
    let LV_SPAN_SNIPPET_STACK_SIZE* = 64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:558:13
else:
  static :
    hint("Declaration of " & "LV_SPAN_SNIPPET_STACK_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_USE_SPINBOX):
  when 1 is static:
    const
      LV_USE_SPINBOX* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:561:9
  else:
    let LV_USE_SPINBOX* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:561:9
else:
  static :
    hint("Declaration of " & "LV_USE_SPINBOX" &
        " already exists, not redeclaring")
when not declared(LV_USE_SPINNER):
  when 1 is static:
    const
      LV_USE_SPINNER* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:563:9
  else:
    let LV_USE_SPINNER* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:563:9
else:
  static :
    hint("Declaration of " & "LV_USE_SPINNER" &
        " already exists, not redeclaring")
when not declared(LV_USE_TABVIEW):
  when 1 is static:
    const
      LV_USE_TABVIEW* = 1    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:565:9
  else:
    let LV_USE_TABVIEW* = 1  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:565:9
else:
  static :
    hint("Declaration of " & "LV_USE_TABVIEW" &
        " already exists, not redeclaring")
when not declared(LV_USE_TILEVIEW):
  when 1 is static:
    const
      LV_USE_TILEVIEW* = 1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:567:9
  else:
    let LV_USE_TILEVIEW* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:567:9
else:
  static :
    hint("Declaration of " & "LV_USE_TILEVIEW" &
        " already exists, not redeclaring")
when not declared(LV_USE_WIN):
  when 1 is static:
    const
      LV_USE_WIN* = 1        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:569:9
  else:
    let LV_USE_WIN* = 1      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:569:9
else:
  static :
    hint("Declaration of " & "LV_USE_WIN" & " already exists, not redeclaring")
when not declared(LV_USE_THEME_DEFAULT):
  when 1 is static:
    const
      LV_USE_THEME_DEFAULT* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:576:9
  else:
    let LV_USE_THEME_DEFAULT* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:576:9
else:
  static :
    hint("Declaration of " & "LV_USE_THEME_DEFAULT" &
        " already exists, not redeclaring")
when not declared(LV_THEME_DEFAULT_DARK):
  when 0 is static:
    const
      LV_THEME_DEFAULT_DARK* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:580:13
  else:
    let LV_THEME_DEFAULT_DARK* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:580:13
else:
  static :
    hint("Declaration of " & "LV_THEME_DEFAULT_DARK" &
        " already exists, not redeclaring")
when not declared(LV_THEME_DEFAULT_GROW):
  when 1 is static:
    const
      LV_THEME_DEFAULT_GROW* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:583:13
  else:
    let LV_THEME_DEFAULT_GROW* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:583:13
else:
  static :
    hint("Declaration of " & "LV_THEME_DEFAULT_GROW" &
        " already exists, not redeclaring")
when not declared(LV_THEME_DEFAULT_TRANSITION_TIME):
  when 80 is static:
    const
      LV_THEME_DEFAULT_TRANSITION_TIME* = 80 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:586:13
  else:
    let LV_THEME_DEFAULT_TRANSITION_TIME* = 80 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:586:13
else:
  static :
    hint("Declaration of " & "LV_THEME_DEFAULT_TRANSITION_TIME" &
        " already exists, not redeclaring")
when not declared(LV_USE_THEME_BASIC):
  when 1 is static:
    const
      LV_USE_THEME_BASIC* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:590:9
  else:
    let LV_USE_THEME_BASIC* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:590:9
else:
  static :
    hint("Declaration of " & "LV_USE_THEME_BASIC" &
        " already exists, not redeclaring")
when not declared(LV_USE_THEME_MONO):
  when 1 is static:
    const
      LV_USE_THEME_MONO* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:593:9
  else:
    let LV_USE_THEME_MONO* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:593:9
else:
  static :
    hint("Declaration of " & "LV_USE_THEME_MONO" &
        " already exists, not redeclaring")
when not declared(LV_USE_FLEX):
  when 1 is static:
    const
      LV_USE_FLEX* = 1       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:600:9
  else:
    let LV_USE_FLEX* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:600:9
else:
  static :
    hint("Declaration of " & "LV_USE_FLEX" & " already exists, not redeclaring")
when not declared(LV_USE_GRID):
  when 1 is static:
    const
      LV_USE_GRID* = 1       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:603:9
  else:
    let LV_USE_GRID* = 1     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:603:9
else:
  static :
    hint("Declaration of " & "LV_USE_GRID" & " already exists, not redeclaring")
when not declared(LV_USE_FS_STDIO):
  when 0 is static:
    const
      LV_USE_FS_STDIO* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:612:9
  else:
    let LV_USE_FS_STDIO* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:612:9
else:
  static :
    hint("Declaration of " & "LV_USE_FS_STDIO" &
        " already exists, not redeclaring")
when not declared(LV_USE_FS_POSIX):
  when 0 is static:
    const
      LV_USE_FS_POSIX* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:620:9
  else:
    let LV_USE_FS_POSIX* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:620:9
else:
  static :
    hint("Declaration of " & "LV_USE_FS_POSIX" &
        " already exists, not redeclaring")
when not declared(LV_USE_FS_WIN32):
  when 0 is static:
    const
      LV_USE_FS_WIN32* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:628:9
  else:
    let LV_USE_FS_WIN32* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:628:9
else:
  static :
    hint("Declaration of " & "LV_USE_FS_WIN32" &
        " already exists, not redeclaring")
when not declared(LV_USE_FS_FATFS):
  when 0 is static:
    const
      LV_USE_FS_FATFS* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:636:9
  else:
    let LV_USE_FS_FATFS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:636:9
else:
  static :
    hint("Declaration of " & "LV_USE_FS_FATFS" &
        " already exists, not redeclaring")
when not declared(LV_USE_FS_LITTLEFS):
  when 0 is static:
    const
      LV_USE_FS_LITTLEFS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:643:9
  else:
    let LV_USE_FS_LITTLEFS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:643:9
else:
  static :
    hint("Declaration of " & "LV_USE_FS_LITTLEFS" &
        " already exists, not redeclaring")
when not declared(LV_USE_PNG):
  when 0 is static:
    const
      LV_USE_PNG* = 0        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:650:9
  else:
    let LV_USE_PNG* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:650:9
else:
  static :
    hint("Declaration of " & "LV_USE_PNG" & " already exists, not redeclaring")
when not declared(LV_USE_BMP):
  when 0 is static:
    const
      LV_USE_BMP* = 0        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:653:9
  else:
    let LV_USE_BMP* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:653:9
else:
  static :
    hint("Declaration of " & "LV_USE_BMP" & " already exists, not redeclaring")
when not declared(LV_USE_SJPG):
  when 0 is static:
    const
      LV_USE_SJPG* = 0       ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:657:9
  else:
    let LV_USE_SJPG* = 0     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:657:9
else:
  static :
    hint("Declaration of " & "LV_USE_SJPG" & " already exists, not redeclaring")
when not declared(LV_USE_GIF):
  when 0 is static:
    const
      LV_USE_GIF* = 0        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:660:9
  else:
    let LV_USE_GIF* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:660:9
else:
  static :
    hint("Declaration of " & "LV_USE_GIF" & " already exists, not redeclaring")
when not declared(LV_USE_QRCODE):
  when 0 is static:
    const
      LV_USE_QRCODE* = 0     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:663:9
  else:
    let LV_USE_QRCODE* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:663:9
else:
  static :
    hint("Declaration of " & "LV_USE_QRCODE" &
        " already exists, not redeclaring")
when not declared(LV_USE_FREETYPE):
  when 0 is static:
    const
      LV_USE_FREETYPE* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:666:9
  else:
    let LV_USE_FREETYPE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:666:9
else:
  static :
    hint("Declaration of " & "LV_USE_FREETYPE" &
        " already exists, not redeclaring")
when not declared(LV_USE_TINY_TTF):
  when 0 is static:
    const
      LV_USE_TINY_TTF* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:683:9
  else:
    let LV_USE_TINY_TTF* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:683:9
else:
  static :
    hint("Declaration of " & "LV_USE_TINY_TTF" &
        " already exists, not redeclaring")
when not declared(LV_USE_RLOTTIE):
  when 0 is static:
    const
      LV_USE_RLOTTIE* = 0    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:690:9
  else:
    let LV_USE_RLOTTIE* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:690:9
else:
  static :
    hint("Declaration of " & "LV_USE_RLOTTIE" &
        " already exists, not redeclaring")
when not declared(LV_USE_FFMPEG):
  when 0 is static:
    const
      LV_USE_FFMPEG* = 0     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:694:9
  else:
    let LV_USE_FFMPEG* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:694:9
else:
  static :
    hint("Declaration of " & "LV_USE_FFMPEG" &
        " already exists, not redeclaring")
when not declared(LV_USE_SNAPSHOT):
  when 0 is static:
    const
      LV_USE_SNAPSHOT* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:705:9
  else:
    let LV_USE_SNAPSHOT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:705:9
else:
  static :
    hint("Declaration of " & "LV_USE_SNAPSHOT" &
        " already exists, not redeclaring")
when not declared(LV_USE_MONKEY):
  when 0 is static:
    const
      LV_USE_MONKEY* = 0     ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:708:9
  else:
    let LV_USE_MONKEY* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:708:9
else:
  static :
    hint("Declaration of " & "LV_USE_MONKEY" &
        " already exists, not redeclaring")
when not declared(LV_USE_GRIDNAV):
  when 0 is static:
    const
      LV_USE_GRIDNAV* = 0    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:711:9
  else:
    let LV_USE_GRIDNAV* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:711:9
else:
  static :
    hint("Declaration of " & "LV_USE_GRIDNAV" &
        " already exists, not redeclaring")
when not declared(LV_USE_FRAGMENT):
  when 0 is static:
    const
      LV_USE_FRAGMENT* = 0   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:714:9
  else:
    let LV_USE_FRAGMENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:714:9
else:
  static :
    hint("Declaration of " & "LV_USE_FRAGMENT" &
        " already exists, not redeclaring")
when not declared(LV_USE_IMGFONT):
  when 0 is static:
    const
      LV_USE_IMGFONT* = 0    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:717:9
  else:
    let LV_USE_IMGFONT* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:717:9
else:
  static :
    hint("Declaration of " & "LV_USE_IMGFONT" &
        " already exists, not redeclaring")
when not declared(LV_USE_MSG):
  when 0 is static:
    const
      LV_USE_MSG* = 0        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:720:9
  else:
    let LV_USE_MSG* = 0      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:720:9
else:
  static :
    hint("Declaration of " & "LV_USE_MSG" & " already exists, not redeclaring")
when not declared(LV_USE_IME_PINYIN):
  when 0 is static:
    const
      LV_USE_IME_PINYIN* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:724:9
  else:
    let LV_USE_IME_PINYIN* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:724:9
else:
  static :
    hint("Declaration of " & "LV_USE_IME_PINYIN" &
        " already exists, not redeclaring")
when not declared(LV_BUILD_EXAMPLES):
  when 1 is static:
    const
      LV_BUILD_EXAMPLES* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:745:9
  else:
    let LV_BUILD_EXAMPLES* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:745:9
else:
  static :
    hint("Declaration of " & "LV_BUILD_EXAMPLES" &
        " already exists, not redeclaring")
when not declared(LV_USE_DEMO_WIDGETS):
  when 0 is static:
    const
      LV_USE_DEMO_WIDGETS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:752:9
  else:
    let LV_USE_DEMO_WIDGETS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:752:9
else:
  static :
    hint("Declaration of " & "LV_USE_DEMO_WIDGETS" &
        " already exists, not redeclaring")
when not declared(LV_USE_DEMO_KEYPAD_AND_ENCODER):
  when 0 is static:
    const
      LV_USE_DEMO_KEYPAD_AND_ENCODER* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:758:9
  else:
    let LV_USE_DEMO_KEYPAD_AND_ENCODER* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:758:9
else:
  static :
    hint("Declaration of " & "LV_USE_DEMO_KEYPAD_AND_ENCODER" &
        " already exists, not redeclaring")
when not declared(LV_USE_DEMO_BENCHMARK):
  when 0 is static:
    const
      LV_USE_DEMO_BENCHMARK* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:761:9
  else:
    let LV_USE_DEMO_BENCHMARK* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:761:9
else:
  static :
    hint("Declaration of " & "LV_USE_DEMO_BENCHMARK" &
        " already exists, not redeclaring")
when not declared(LV_USE_DEMO_STRESS):
  when 0 is static:
    const
      LV_USE_DEMO_STRESS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:768:9
  else:
    let LV_USE_DEMO_STRESS* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:768:9
else:
  static :
    hint("Declaration of " & "LV_USE_DEMO_STRESS" &
        " already exists, not redeclaring")
when not declared(LV_USE_DEMO_MUSIC):
  when 0 is static:
    const
      LV_USE_DEMO_MUSIC* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:771:9
  else:
    let LV_USE_DEMO_MUSIC* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lv_conf.h:771:9
else:
  static :
    hint("Declaration of " & "LV_USE_DEMO_MUSIC" &
        " already exists, not redeclaring")
when not declared(LV_LOG_LEVEL_NONE):
  when 5 is static:
    const
      LV_LOG_LEVEL_NONE* = 5 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:32:9
  else:
    let LV_LOG_LEVEL_NONE* = 5 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:32:9
else:
  static :
    hint("Declaration of " & "LV_LOG_LEVEL_NONE" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_MEM):
  when 0 is static:
    const
      LV_LOG_TRACE_MEM* = 0  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2518:13
  else:
    let LV_LOG_TRACE_MEM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2518:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_MEM" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_TIMER):
  when 0 is static:
    const
      LV_LOG_TRACE_TIMER* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2519:13
  else:
    let LV_LOG_TRACE_TIMER* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2519:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_TIMER" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_INDEV):
  when 0 is static:
    const
      LV_LOG_TRACE_INDEV* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2520:13
  else:
    let LV_LOG_TRACE_INDEV* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2520:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_INDEV" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_DISP_REFR):
  when 0 is static:
    const
      LV_LOG_TRACE_DISP_REFR* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2521:13
  else:
    let LV_LOG_TRACE_DISP_REFR* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2521:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_DISP_REFR" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_EVENT):
  when 0 is static:
    const
      LV_LOG_TRACE_EVENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2522:13
  else:
    let LV_LOG_TRACE_EVENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2522:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_EVENT" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_OBJ_CREATE):
  when 0 is static:
    const
      LV_LOG_TRACE_OBJ_CREATE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2523:13
  else:
    let LV_LOG_TRACE_OBJ_CREATE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2523:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_OBJ_CREATE" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_LAYOUT):
  when 0 is static:
    const
      LV_LOG_TRACE_LAYOUT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2524:13
  else:
    let LV_LOG_TRACE_LAYOUT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2524:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_LAYOUT" &
        " already exists, not redeclaring")
when not declared(LV_LOG_TRACE_ANIM):
  when 0 is static:
    const
      LV_LOG_TRACE_ANIM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2525:13
  else:
    let LV_LOG_TRACE_ANIM* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/../lv_conf_internal.h:2525:13
else:
  static :
    hint("Declaration of " & "LV_LOG_TRACE_ANIM" &
        " already exists, not redeclaring")
when not declared(LV_LOG_LEVEL_TRACE):
  when 0 is static:
    const
      LV_LOG_LEVEL_TRACE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:27:9
  else:
    let LV_LOG_LEVEL_TRACE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:27:9
else:
  static :
    hint("Declaration of " & "LV_LOG_LEVEL_TRACE" &
        " already exists, not redeclaring")
when not declared(LV_LOG_LEVEL_INFO):
  when 1 is static:
    const
      LV_LOG_LEVEL_INFO* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:28:9
  else:
    let LV_LOG_LEVEL_INFO* = 1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:28:9
else:
  static :
    hint("Declaration of " & "LV_LOG_LEVEL_INFO" &
        " already exists, not redeclaring")
when not declared(LV_LOG_LEVEL_WARN):
  when 2 is static:
    const
      LV_LOG_LEVEL_WARN* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:29:9
  else:
    let LV_LOG_LEVEL_WARN* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:29:9
else:
  static :
    hint("Declaration of " & "LV_LOG_LEVEL_WARN" &
        " already exists, not redeclaring")
when not declared(LV_LOG_LEVEL_ERROR):
  when 3 is static:
    const
      LV_LOG_LEVEL_ERROR* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:30:9
  else:
    let LV_LOG_LEVEL_ERROR* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:30:9
else:
  static :
    hint("Declaration of " & "LV_LOG_LEVEL_ERROR" &
        " already exists, not redeclaring")
when not declared(LV_LOG_LEVEL_USER):
  when 4 is static:
    const
      LV_LOG_LEVEL_USER* = 4 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:31:9
  else:
    let LV_LOG_LEVEL_USER* = 4 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:31:9
else:
  static :
    hint("Declaration of " & "LV_LOG_LEVEL_USER" &
        " already exists, not redeclaring")
when not declared(internal_LV_LOG_LEVEL_NUM):
  when 6 is static:
    const
      internal_LV_LOG_LEVEL_NUM* = 6 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:33:9
  else:
    let internal_LV_LOG_LEVEL_NUM* = 6 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_log.h:33:9
else:
  static :
    hint("Declaration of " & "internal_LV_LOG_LEVEL_NUM" &
        " already exists, not redeclaring")
when not declared(LV_NO_TIMER_READY):
  when 4294967295 is static:
    const
      LV_NO_TIMER_READY* = 4294967295'i64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_timer.h:28:9
  else:
    let LV_NO_TIMER_READY* = 4294967295'i64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_timer.h:28:9
else:
  static :
    hint("Declaration of " & "LV_NO_TIMER_READY" &
        " already exists, not redeclaring")
when not declared(LV_TRIGO_SIN_MAX):
  when 32767 is static:
    const
      LV_TRIGO_SIN_MAX* = 32767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:22:9
  else:
    let LV_TRIGO_SIN_MAX* = 32767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:22:9
else:
  static :
    hint("Declaration of " & "LV_TRIGO_SIN_MAX" &
        " already exists, not redeclaring")
when not declared(LV_TRIGO_SHIFT):
  when 15 is static:
    const
      LV_TRIGO_SHIFT* = 15   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:23:9
  else:
    let LV_TRIGO_SHIFT* = 15 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:23:9
else:
  static :
    hint("Declaration of " & "LV_TRIGO_SHIFT" &
        " already exists, not redeclaring")
when not declared(LV_BEZIER_VAL_MAX):
  when 1024 is static:
    const
      LV_BEZIER_VAL_MAX* = 1024 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:25:9
  else:
    let LV_BEZIER_VAL_MAX* = 1024 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:25:9
else:
  static :
    hint("Declaration of " & "LV_BEZIER_VAL_MAX" &
        " already exists, not redeclaring")
when not declared(LV_BEZIER_VAL_SHIFT):
  when 10 is static:
    const
      LV_BEZIER_VAL_SHIFT* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:26:9
  else:
    let LV_BEZIER_VAL_SHIFT* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_math.h:26:9
else:
  static :
    hint("Declaration of " & "LV_BEZIER_VAL_SHIFT" &
        " already exists, not redeclaring")
when not declared(LV_ANIM_REPEAT_INFINITE):
  when 65535 is static:
    const
      LV_ANIM_REPEAT_INFINITE* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:26:9
  else:
    let LV_ANIM_REPEAT_INFINITE* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:26:9
else:
  static :
    hint("Declaration of " & "LV_ANIM_REPEAT_INFINITE" &
        " already exists, not redeclaring")
when not declared(LV_ANIM_PLAYTIME_INFINITE):
  when 4294967295 is static:
    const
      LV_ANIM_PLAYTIME_INFINITE* = 4294967295'i64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:27:9
  else:
    let LV_ANIM_PLAYTIME_INFINITE* = 4294967295'i64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/misc/lv_anim.h:27:9
else:
  static :
    hint("Declaration of " & "LV_ANIM_PLAYTIME_INFINITE" &
        " already exists, not redeclaring")
when not declared(PRId32):
  when "d" is static:
    const
      PRId32* = "d"          ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:54:11
  else:
    let PRId32* = "d"        ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:54:11
else:
  static :
    hint("Declaration of " & "PRId32" & " already exists, not redeclaring")
when not declared(PRIu32):
  when "u" is static:
    const
      PRIu32* = "u"          ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:57:11
  else:
    let PRIu32* = "u"        ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:57:11
else:
  static :
    hint("Declaration of " & "PRIu32" & " already exists, not redeclaring")
when not declared(PRIx32):
  when "x" is static:
    const
      PRIx32* = "x"          ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:58:11
  else:
    let PRIx32* = "x"        ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:58:11
else:
  static :
    hint("Declaration of " & "PRIx32" & " already exists, not redeclaring")
when not declared(PRIX32_const):
  when "X" is static:
    const
      PRIX32_const* = "X"    ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:59:11
  else:
    let PRIX32_const* = "X"  ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/_inttypes.h:59:11
else:
  static :
    hint("Declaration of " & "PRIX32_const" & " already exists, not redeclaring")
when not declared(LV_SYMBOL_BULLET):
  when "\\xE2\\x80\\xA2" is static:
    const
      LV_SYMBOL_BULLET* = "\\xE2\\x80\\xA2" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:14:9
  else:
    let LV_SYMBOL_BULLET* = "\\xE2\\x80\\xA2" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:14:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BULLET" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_AUDIO):
  when "\\xEF\\x80\\x81" is static:
    const
      LV_SYMBOL_AUDIO* = "\\xEF\\x80\\x81" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:36:9
  else:
    let LV_SYMBOL_AUDIO* = "\\xEF\\x80\\x81" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:36:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_AUDIO" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_VIDEO):
  when "\\xEF\\x80\\x88" is static:
    const
      LV_SYMBOL_VIDEO* = "\\xEF\\x80\\x88" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:40:9
  else:
    let LV_SYMBOL_VIDEO* = "\\xEF\\x80\\x88" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:40:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_VIDEO" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_LIST):
  when "\\xEF\\x80\\x8B" is static:
    const
      LV_SYMBOL_LIST* = "\\xEF\\x80\\x8B" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:44:9
  else:
    let LV_SYMBOL_LIST* = "\\xEF\\x80\\x8B" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:44:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_LIST" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_OK):
  when "\\xEF\\x80\\x8C" is static:
    const
      LV_SYMBOL_OK* = "\\xEF\\x80\\x8C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:48:9
  else:
    let LV_SYMBOL_OK* = "\\xEF\\x80\\x8C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:48:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_OK" & " already exists, not redeclaring")
when not declared(LV_SYMBOL_CLOSE):
  when "\\xEF\\x80\\x8D" is static:
    const
      LV_SYMBOL_CLOSE* = "\\xEF\\x80\\x8D" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:52:9
  else:
    let LV_SYMBOL_CLOSE* = "\\xEF\\x80\\x8D" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:52:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_CLOSE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_POWER):
  when "\\xEF\\x80\\x91" is static:
    const
      LV_SYMBOL_POWER* = "\\xEF\\x80\\x91" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:56:9
  else:
    let LV_SYMBOL_POWER* = "\\xEF\\x80\\x91" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:56:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_POWER" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_SETTINGS):
  when "\\xEF\\x80\\x93" is static:
    const
      LV_SYMBOL_SETTINGS* = "\\xEF\\x80\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:60:9
  else:
    let LV_SYMBOL_SETTINGS* = "\\xEF\\x80\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:60:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_SETTINGS" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_HOME):
  when "\\xEF\\x80\\x95" is static:
    const
      LV_SYMBOL_HOME* = "\\xEF\\x80\\x95" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:64:9
  else:
    let LV_SYMBOL_HOME* = "\\xEF\\x80\\x95" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:64:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_HOME" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_DOWNLOAD):
  when "\\xEF\\x80\\x99" is static:
    const
      LV_SYMBOL_DOWNLOAD* = "\\xEF\\x80\\x99" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:68:9
  else:
    let LV_SYMBOL_DOWNLOAD* = "\\xEF\\x80\\x99" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:68:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_DOWNLOAD" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_DRIVE):
  when "\\xEF\\x80\\x9C" is static:
    const
      LV_SYMBOL_DRIVE* = "\\xEF\\x80\\x9C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:72:9
  else:
    let LV_SYMBOL_DRIVE* = "\\xEF\\x80\\x9C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:72:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_DRIVE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_REFRESH):
  when "\\xEF\\x80\\xA1" is static:
    const
      LV_SYMBOL_REFRESH* = "\\xEF\\x80\\xA1" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:76:9
  else:
    let LV_SYMBOL_REFRESH* = "\\xEF\\x80\\xA1" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:76:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_REFRESH" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_MUTE):
  when "\\xEF\\x80\\xA6" is static:
    const
      LV_SYMBOL_MUTE* = "\\xEF\\x80\\xA6" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:80:9
  else:
    let LV_SYMBOL_MUTE* = "\\xEF\\x80\\xA6" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:80:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_MUTE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_VOLUME_MID):
  when "\\xEF\\x80\\xA7" is static:
    const
      LV_SYMBOL_VOLUME_MID* = "\\xEF\\x80\\xA7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:84:9
  else:
    let LV_SYMBOL_VOLUME_MID* = "\\xEF\\x80\\xA7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:84:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_VOLUME_MID" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_VOLUME_MAX):
  when "\\xEF\\x80\\xA8" is static:
    const
      LV_SYMBOL_VOLUME_MAX* = "\\xEF\\x80\\xA8" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:88:9
  else:
    let LV_SYMBOL_VOLUME_MAX* = "\\xEF\\x80\\xA8" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:88:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_VOLUME_MAX" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_IMAGE):
  when "\\xEF\\x80\\xBE" is static:
    const
      LV_SYMBOL_IMAGE* = "\\xEF\\x80\\xBE" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:92:9
  else:
    let LV_SYMBOL_IMAGE* = "\\xEF\\x80\\xBE" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:92:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_IMAGE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_TINT):
  when "\\xEF\\x81\\x83" is static:
    const
      LV_SYMBOL_TINT* = "\\xEF\\x81\\x83" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:96:9
  else:
    let LV_SYMBOL_TINT* = "\\xEF\\x81\\x83" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:96:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_TINT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_PREV):
  when "\\xEF\\x81\\x88" is static:
    const
      LV_SYMBOL_PREV* = "\\xEF\\x81\\x88" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:100:9
  else:
    let LV_SYMBOL_PREV* = "\\xEF\\x81\\x88" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:100:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_PREV" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_PLAY):
  when "\\xEF\\x81\\x8B" is static:
    const
      LV_SYMBOL_PLAY* = "\\xEF\\x81\\x8B" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:104:9
  else:
    let LV_SYMBOL_PLAY* = "\\xEF\\x81\\x8B" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:104:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_PLAY" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_PAUSE):
  when "\\xEF\\x81\\x8C" is static:
    const
      LV_SYMBOL_PAUSE* = "\\xEF\\x81\\x8C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:108:9
  else:
    let LV_SYMBOL_PAUSE* = "\\xEF\\x81\\x8C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:108:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_PAUSE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_STOP):
  when "\\xEF\\x81\\x8D" is static:
    const
      LV_SYMBOL_STOP* = "\\xEF\\x81\\x8D" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:112:9
  else:
    let LV_SYMBOL_STOP* = "\\xEF\\x81\\x8D" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:112:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_STOP" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_NEXT):
  when "\\xEF\\x81\\x91" is static:
    const
      LV_SYMBOL_NEXT* = "\\xEF\\x81\\x91" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:116:9
  else:
    let LV_SYMBOL_NEXT* = "\\xEF\\x81\\x91" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:116:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_NEXT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_EJECT):
  when "\\xEF\\x81\\x92" is static:
    const
      LV_SYMBOL_EJECT* = "\\xEF\\x81\\x92" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:120:9
  else:
    let LV_SYMBOL_EJECT* = "\\xEF\\x81\\x92" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:120:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_EJECT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_LEFT):
  when "\\xEF\\x81\\x93" is static:
    const
      LV_SYMBOL_LEFT* = "\\xEF\\x81\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:124:9
  else:
    let LV_SYMBOL_LEFT* = "\\xEF\\x81\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:124:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_LEFT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_RIGHT):
  when "\\xEF\\x81\\x94" is static:
    const
      LV_SYMBOL_RIGHT* = "\\xEF\\x81\\x94" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:128:9
  else:
    let LV_SYMBOL_RIGHT* = "\\xEF\\x81\\x94" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:128:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_RIGHT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_PLUS):
  when "\\xEF\\x81\\xA7" is static:
    const
      LV_SYMBOL_PLUS* = "\\xEF\\x81\\xA7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:132:9
  else:
    let LV_SYMBOL_PLUS* = "\\xEF\\x81\\xA7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:132:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_PLUS" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_MINUS):
  when "\\xEF\\x81\\xA8" is static:
    const
      LV_SYMBOL_MINUS* = "\\xEF\\x81\\xA8" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:136:9
  else:
    let LV_SYMBOL_MINUS* = "\\xEF\\x81\\xA8" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:136:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_MINUS" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_EYE_OPEN):
  when "\\xEF\\x81\\xAE" is static:
    const
      LV_SYMBOL_EYE_OPEN* = "\\xEF\\x81\\xAE" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:140:9
  else:
    let LV_SYMBOL_EYE_OPEN* = "\\xEF\\x81\\xAE" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:140:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_EYE_OPEN" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_EYE_CLOSE):
  when "\\xEF\\x81\\xB0" is static:
    const
      LV_SYMBOL_EYE_CLOSE* = "\\xEF\\x81\\xB0" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:144:9
  else:
    let LV_SYMBOL_EYE_CLOSE* = "\\xEF\\x81\\xB0" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:144:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_EYE_CLOSE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_WARNING):
  when "\\xEF\\x81\\xB1" is static:
    const
      LV_SYMBOL_WARNING* = "\\xEF\\x81\\xB1" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:148:9
  else:
    let LV_SYMBOL_WARNING* = "\\xEF\\x81\\xB1" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:148:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_WARNING" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_SHUFFLE):
  when "\\xEF\\x81\\xB4" is static:
    const
      LV_SYMBOL_SHUFFLE* = "\\xEF\\x81\\xB4" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:152:9
  else:
    let LV_SYMBOL_SHUFFLE* = "\\xEF\\x81\\xB4" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:152:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_SHUFFLE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_UP):
  when "\\xEF\\x81\\xB7" is static:
    const
      LV_SYMBOL_UP* = "\\xEF\\x81\\xB7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:156:9
  else:
    let LV_SYMBOL_UP* = "\\xEF\\x81\\xB7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:156:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_UP" & " already exists, not redeclaring")
when not declared(LV_SYMBOL_DOWN):
  when "\\xEF\\x81\\xB8" is static:
    const
      LV_SYMBOL_DOWN* = "\\xEF\\x81\\xB8" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:160:9
  else:
    let LV_SYMBOL_DOWN* = "\\xEF\\x81\\xB8" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:160:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_DOWN" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_LOOP):
  when "\\xEF\\x81\\xB9" is static:
    const
      LV_SYMBOL_LOOP* = "\\xEF\\x81\\xB9" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:164:9
  else:
    let LV_SYMBOL_LOOP* = "\\xEF\\x81\\xB9" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:164:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_LOOP" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_DIRECTORY):
  when "\\xEF\\x81\\xBB" is static:
    const
      LV_SYMBOL_DIRECTORY* = "\\xEF\\x81\\xBB" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:168:9
  else:
    let LV_SYMBOL_DIRECTORY* = "\\xEF\\x81\\xBB" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:168:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_DIRECTORY" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_UPLOAD):
  when "\\xEF\\x82\\x93" is static:
    const
      LV_SYMBOL_UPLOAD* = "\\xEF\\x82\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:172:9
  else:
    let LV_SYMBOL_UPLOAD* = "\\xEF\\x82\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:172:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_UPLOAD" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_CALL):
  when "\\xEF\\x82\\x95" is static:
    const
      LV_SYMBOL_CALL* = "\\xEF\\x82\\x95" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:176:9
  else:
    let LV_SYMBOL_CALL* = "\\xEF\\x82\\x95" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:176:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_CALL" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_CUT):
  when "\\xEF\\x83\\x84" is static:
    const
      LV_SYMBOL_CUT* = "\\xEF\\x83\\x84" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:180:9
  else:
    let LV_SYMBOL_CUT* = "\\xEF\\x83\\x84" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:180:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_CUT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_COPY):
  when "\\xEF\\x83\\x85" is static:
    const
      LV_SYMBOL_COPY* = "\\xEF\\x83\\x85" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:184:9
  else:
    let LV_SYMBOL_COPY* = "\\xEF\\x83\\x85" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:184:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_COPY" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_SAVE):
  when "\\xEF\\x83\\x87" is static:
    const
      LV_SYMBOL_SAVE* = "\\xEF\\x83\\x87" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:188:9
  else:
    let LV_SYMBOL_SAVE* = "\\xEF\\x83\\x87" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:188:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_SAVE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BARS):
  when "\\xEF\\x83\\x89" is static:
    const
      LV_SYMBOL_BARS* = "\\xEF\\x83\\x89" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:192:9
  else:
    let LV_SYMBOL_BARS* = "\\xEF\\x83\\x89" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:192:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BARS" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_ENVELOPE):
  when "\\xEF\\x83\\xA0" is static:
    const
      LV_SYMBOL_ENVELOPE* = "\\xEF\\x83\\xA0" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:196:9
  else:
    let LV_SYMBOL_ENVELOPE* = "\\xEF\\x83\\xA0" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:196:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_ENVELOPE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_CHARGE):
  when "\\xEF\\x83\\xA7" is static:
    const
      LV_SYMBOL_CHARGE* = "\\xEF\\x83\\xA7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:200:9
  else:
    let LV_SYMBOL_CHARGE* = "\\xEF\\x83\\xA7" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:200:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_CHARGE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_PASTE):
  when "\\xEF\\x83\\xAA" is static:
    const
      LV_SYMBOL_PASTE* = "\\xEF\\x83\\xAA" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:204:9
  else:
    let LV_SYMBOL_PASTE* = "\\xEF\\x83\\xAA" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:204:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_PASTE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BELL):
  when "\\xEF\\x83\\xB3" is static:
    const
      LV_SYMBOL_BELL* = "\\xEF\\x83\\xB3" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:208:9
  else:
    let LV_SYMBOL_BELL* = "\\xEF\\x83\\xB3" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:208:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BELL" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_KEYBOARD):
  when "\\xEF\\x84\\x9C" is static:
    const
      LV_SYMBOL_KEYBOARD* = "\\xEF\\x84\\x9C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:212:9
  else:
    let LV_SYMBOL_KEYBOARD* = "\\xEF\\x84\\x9C" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:212:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_KEYBOARD" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_GPS):
  when "\\xEF\\x84\\xA4" is static:
    const
      LV_SYMBOL_GPS* = "\\xEF\\x84\\xA4" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:216:9
  else:
    let LV_SYMBOL_GPS* = "\\xEF\\x84\\xA4" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:216:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_GPS" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_FILE):
  when "\\xEF\\x85\\x9B" is static:
    const
      LV_SYMBOL_FILE* = "\\xEF\\x85\\x9B" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:220:9
  else:
    let LV_SYMBOL_FILE* = "\\xEF\\x85\\x9B" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:220:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_FILE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_WIFI):
  when "\\xEF\\x87\\xAB" is static:
    const
      LV_SYMBOL_WIFI* = "\\xEF\\x87\\xAB" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:224:9
  else:
    let LV_SYMBOL_WIFI* = "\\xEF\\x87\\xAB" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:224:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_WIFI" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BATTERY_FULL):
  when "\\xEF\\x89\\x80" is static:
    const
      LV_SYMBOL_BATTERY_FULL* = "\\xEF\\x89\\x80" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:228:9
  else:
    let LV_SYMBOL_BATTERY_FULL* = "\\xEF\\x89\\x80" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:228:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BATTERY_FULL" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BATTERY_3):
  when "\\xEF\\x89\\x81" is static:
    const
      LV_SYMBOL_BATTERY_3* = "\\xEF\\x89\\x81" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:232:9
  else:
    let LV_SYMBOL_BATTERY_3* = "\\xEF\\x89\\x81" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:232:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BATTERY_3" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BATTERY_2):
  when "\\xEF\\x89\\x82" is static:
    const
      LV_SYMBOL_BATTERY_2* = "\\xEF\\x89\\x82" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:236:9
  else:
    let LV_SYMBOL_BATTERY_2* = "\\xEF\\x89\\x82" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:236:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BATTERY_2" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BATTERY_1):
  when "\\xEF\\x89\\x83" is static:
    const
      LV_SYMBOL_BATTERY_1* = "\\xEF\\x89\\x83" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:240:9
  else:
    let LV_SYMBOL_BATTERY_1* = "\\xEF\\x89\\x83" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:240:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BATTERY_1" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BATTERY_EMPTY):
  when "\\xEF\\x89\\x84" is static:
    const
      LV_SYMBOL_BATTERY_EMPTY* = "\\xEF\\x89\\x84" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:244:9
  else:
    let LV_SYMBOL_BATTERY_EMPTY* = "\\xEF\\x89\\x84" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:244:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BATTERY_EMPTY" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_USB):
  when "\\xEF\\x8a\\x87" is static:
    const
      LV_SYMBOL_USB* = "\\xEF\\x8a\\x87" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:248:9
  else:
    let LV_SYMBOL_USB* = "\\xEF\\x8a\\x87" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:248:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_USB" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BLUETOOTH):
  when "\\xEF\\x8a\\x93" is static:
    const
      LV_SYMBOL_BLUETOOTH* = "\\xEF\\x8a\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:252:9
  else:
    let LV_SYMBOL_BLUETOOTH* = "\\xEF\\x8a\\x93" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:252:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BLUETOOTH" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_TRASH):
  when "\\xEF\\x8B\\xAD" is static:
    const
      LV_SYMBOL_TRASH* = "\\xEF\\x8B\\xAD" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:256:9
  else:
    let LV_SYMBOL_TRASH* = "\\xEF\\x8B\\xAD" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:256:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_TRASH" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_EDIT):
  when "\\xEF\\x8C\\x84" is static:
    const
      LV_SYMBOL_EDIT* = "\\xEF\\x8C\\x84" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:260:9
  else:
    let LV_SYMBOL_EDIT* = "\\xEF\\x8C\\x84" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:260:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_EDIT" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_BACKSPACE):
  when "\\xEF\\x95\\x9A" is static:
    const
      LV_SYMBOL_BACKSPACE* = "\\xEF\\x95\\x9A" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:264:9
  else:
    let LV_SYMBOL_BACKSPACE* = "\\xEF\\x95\\x9A" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:264:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_BACKSPACE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_SD_CARD):
  when "\\xEF\\x9F\\x82" is static:
    const
      LV_SYMBOL_SD_CARD* = "\\xEF\\x9F\\x82" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:268:9
  else:
    let LV_SYMBOL_SD_CARD* = "\\xEF\\x9F\\x82" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:268:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_SD_CARD" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_NEW_LINE):
  when "\\xEF\\xA2\\xA2" is static:
    const
      LV_SYMBOL_NEW_LINE* = "\\xEF\\xA2\\xA2" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:272:9
  else:
    let LV_SYMBOL_NEW_LINE* = "\\xEF\\xA2\\xA2" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:272:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_NEW_LINE" &
        " already exists, not redeclaring")
when not declared(LV_SYMBOL_DUMMY):
  when "\\xEF\\xA3\\xBF" is static:
    const
      LV_SYMBOL_DUMMY* = "\\xEF\\xA3\\xBF" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:277:9
  else:
    let LV_SYMBOL_DUMMY* = "\\xEF\\xA3\\xBF" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_symbol_def.h:277:9
else:
  static :
    hint("Declaration of " & "LV_SYMBOL_DUMMY" &
        " already exists, not redeclaring")
when not declared(internal_LV_COORD_TYPE_SHIFT):
  when cast[cuint](13'i64) is static:
    const
      internal_LV_COORD_TYPE_SHIFT* = cast[cuint](13'i64) ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:257:9
  else:
    let internal_LV_COORD_TYPE_SHIFT* = cast[cuint](13'i64) ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/../misc/lv_area.h:257:9
else:
  static :
    hint("Declaration of " & "internal_LV_COORD_TYPE_SHIFT" &
        " already exists, not redeclaring")
when not declared(LV_IMGFONT_BPP):
  when 9 is static:
    const
      LV_IMGFONT_BPP* = 9    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:29:9
  else:
    let LV_IMGFONT_BPP* = 9  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/../font/lv_font.h:29:9
else:
  static :
    hint("Declaration of " & "LV_IMGFONT_BPP" &
        " already exists, not redeclaring")
when not declared(LV_OPA_MIN):
  when 2 is static:
    const
      LV_OPA_MIN* = 2        ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:57:9
  else:
    let LV_OPA_MIN* = 2      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:57:9
else:
  static :
    hint("Declaration of " & "LV_OPA_MIN" & " already exists, not redeclaring")
when not declared(LV_OPA_MAX):
  when 253 is static:
    const
      LV_OPA_MAX* = 253      ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:58:9
  else:
    let LV_OPA_MAX* = 253    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:58:9
else:
  static :
    hint("Declaration of " & "LV_OPA_MAX" & " already exists, not redeclaring")
when not declared(LV_COLOR_SIZE):
  when 16 is static:
    const
      LV_COLOR_SIZE* = 16    ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:65:9
  else:
    let LV_COLOR_SIZE* = 16  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:65:9
else:
  static :
    hint("Declaration of " & "LV_COLOR_SIZE" &
        " already exists, not redeclaring")
when not declared(internal_LV_COLOR_HAS_MODERN_CPP):
  when 0 is static:
    const
      internal_LV_COLOR_HAS_MODERN_CPP* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:90:9
  else:
    let internal_LV_COLOR_HAS_MODERN_CPP* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:90:9
else:
  static :
    hint("Declaration of " & "internal_LV_COLOR_HAS_MODERN_CPP" &
        " already exists, not redeclaring")
when not declared(internal_LV_COLOR_MAKE_TYPE_HELPER):
  when lv_color_t_570426405 is typedesc:
    type
      internal_LV_COLOR_MAKE_TYPE_HELPER* = lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:97:9
  else:
    when lv_color_t_570426405 is static:
      const
        internal_LV_COLOR_MAKE_TYPE_HELPER* = lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:97:9
    else:
      let internal_LV_COLOR_MAKE_TYPE_HELPER* = lv_color_t_570426405 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_color.h:97:9
else:
  static :
    hint("Declaration of " & "internal_LV_COLOR_MAKE_TYPE_HELPER" &
        " already exists, not redeclaring")
when not declared(LV_TXT_ENC_ASCII):
  when 2 is static:
    const
      LV_TXT_ENC_ASCII* = 2  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:33:9
  else:
    let LV_TXT_ENC_ASCII* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_txt.h:33:9
else:
  static :
    hint("Declaration of " & "LV_TXT_ENC_ASCII" &
        " already exists, not redeclaring")
when not declared(LV_BIDI_LRO):
  when "\\xE2\\x80\\xAD" is static:
    const
      LV_BIDI_LRO* = "\\xE2\\x80\\xAD" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_bidi.h:27:9
  else:
    let LV_BIDI_LRO* = "\\xE2\\x80\\xAD" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_bidi.h:27:9
else:
  static :
    hint("Declaration of " & "LV_BIDI_LRO" & " already exists, not redeclaring")
when not declared(LV_BIDI_RLO):
  when "\\xE2\\x80\\xAE" is static:
    const
      LV_BIDI_RLO* = "\\xE2\\x80\\xAE" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_bidi.h:28:9
  else:
    let LV_BIDI_RLO* = "\\xE2\\x80\\xAE" ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_bidi.h:28:9
else:
  static :
    hint("Declaration of " & "LV_BIDI_RLO" & " already exists, not redeclaring")
when not declared(LV_STYLE_SENTINEL_VALUE):
  when 2864434397 is static:
    const
      LV_STYLE_SENTINEL_VALUE* = 2864434397'i64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:31:9
  else:
    let LV_STYLE_SENTINEL_VALUE* = 2864434397'i64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:31:9
else:
  static :
    hint("Declaration of " & "LV_STYLE_SENTINEL_VALUE" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_PROP_FLAG_NONE):
  when 0 is static:
    const
      LV_STYLE_PROP_FLAG_NONE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:38:9
  else:
    let LV_STYLE_PROP_FLAG_NONE* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:38:9
else:
  static :
    hint("Declaration of " & "LV_STYLE_PROP_FLAG_NONE" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_PROP_ALL):
  when 31 is static:
    const
      LV_STYLE_PROP_ALL* = 31 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:44:9
  else:
    let LV_STYLE_PROP_ALL* = 31 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:44:9
else:
  static :
    hint("Declaration of " & "LV_STYLE_PROP_ALL" &
        " already exists, not redeclaring")
when not declared(LV_IMG_ZOOM_NONE):
  when 256 is static:
    const
      LV_IMG_ZOOM_NONE* = 256 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:49:9
  else:
    let LV_IMG_ZOOM_NONE* = 256 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:49:9
else:
  static :
    hint("Declaration of " & "LV_IMG_ZOOM_NONE" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_PROP_META_INHERIT):
  when 32768 is static:
    const
      LV_STYLE_PROP_META_INHERIT* = 32768 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:73:9
  else:
    let LV_STYLE_PROP_META_INHERIT* = 32768 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:73:9
else:
  static :
    hint("Declaration of " & "LV_STYLE_PROP_META_INHERIT" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_PROP_META_INITIAL):
  when 16384 is static:
    const
      LV_STYLE_PROP_META_INITIAL* = 16384 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:74:9
  else:
    let LV_STYLE_PROP_META_INITIAL* = 16384 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_style.h:74:9
else:
  static :
    hint("Declaration of " & "LV_STYLE_PROP_META_INITIAL" &
        " already exists, not redeclaring")
when not declared(LV_IMG_PX_SIZE_ALPHA_BYTE):
  when 3 is static:
    const
      LV_IMG_PX_SIZE_ALPHA_BYTE* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:27:9
  else:
    let LV_IMG_PX_SIZE_ALPHA_BYTE* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:27:9
else:
  static :
    hint("Declaration of " & "LV_IMG_PX_SIZE_ALPHA_BYTE" &
        " already exists, not redeclaring")
when not declared(internal_LV_ZOOM_INV_UPSCALE):
  when 5 is static:
    const
      internal_LV_ZOOM_INV_UPSCALE* = 5 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:48:9
  else:
    let internal_LV_ZOOM_INV_UPSCALE* = 5 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_img_buf.h:48:9
else:
  static :
    hint("Declaration of " & "internal_LV_ZOOM_INV_UPSCALE" &
        " already exists, not redeclaring")
when not declared(LV_FS_MAX_FN_LENGTH):
  when 64 is static:
    const
      LV_FS_MAX_FN_LENGTH* = 64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:24:9
  else:
    let LV_FS_MAX_FN_LENGTH* = 64 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:24:9
else:
  static :
    hint("Declaration of " & "LV_FS_MAX_FN_LENGTH" &
        " already exists, not redeclaring")
when not declared(LV_FS_MAX_PATH_LENGTH):
  when 256 is static:
    const
      LV_FS_MAX_PATH_LENGTH* = 256 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:25:9
  else:
    let LV_FS_MAX_PATH_LENGTH* = 256 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/../misc/lv_fs.h:25:9
else:
  static :
    hint("Declaration of " & "LV_FS_MAX_PATH_LENGTH" &
        " already exists, not redeclaring")
when not declared(internal_DITHER_GRADIENT):
  when 0 is static:
    const
      internal_DITHER_GRADIENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/lv_draw_sw_dither.h:25:9
  else:
    let internal_DITHER_GRADIENT* = 0 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/sw/lv_draw_sw_dither.h:25:9
else:
  static :
    hint("Declaration of " & "internal_DITHER_GRADIENT" &
        " already exists, not redeclaring")
when not declared(LV_RADIUS_CIRCLE):
  when 32767 is static:
    const
      LV_RADIUS_CIRCLE* = 32767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_rect.h:25:9
  else:
    let LV_RADIUS_CIRCLE* = 32767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_rect.h:25:9
else:
  static :
    hint("Declaration of " & "LV_RADIUS_CIRCLE" &
        " already exists, not redeclaring")
when not declared(LV_DRAW_LABEL_NO_TXT_SEL):
  when 65535 is static:
    const
      LV_DRAW_LABEL_NO_TXT_SEL* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_label.h:24:9
  else:
    let LV_DRAW_LABEL_NO_TXT_SEL* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_label.h:24:9
else:
  static :
    hint("Declaration of " & "LV_DRAW_LABEL_NO_TXT_SEL" &
        " already exists, not redeclaring")
when not declared(LV_MASK_ID_INV):
  when -1 is static:
    const
      LV_MASK_ID_INV* = -1   ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:25:9
  else:
    let LV_MASK_ID_INV* = -1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:25:9
else:
  static :
    hint("Declaration of " & "LV_MASK_ID_INV" &
        " already exists, not redeclaring")
when not declared(internal_LV_MASK_MAX_NUM):
  when 16 is static:
    const
      internal_LV_MASK_MAX_NUM* = 16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:27:10
  else:
    let internal_LV_MASK_MAX_NUM* = 16 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/../draw/lv_draw_mask.h:27:10
else:
  static :
    hint("Declaration of " & "internal_LV_MASK_MAX_NUM" &
        " already exists, not redeclaring")
when not declared(LV_INV_BUF_SIZE):
  when 32 is static:
    const
      LV_INV_BUF_SIZE* = 32  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:32:9
  else:
    let LV_INV_BUF_SIZE* = 32 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_disp.h:32:9
else:
  static :
    hint("Declaration of " & "LV_INV_BUF_SIZE" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_SCROLL_LIMIT):
  when 10 is static:
    const
      LV_INDEV_DEF_SCROLL_LIMIT* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:30:9
  else:
    let LV_INDEV_DEF_SCROLL_LIMIT* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:30:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_SCROLL_LIMIT" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_SCROLL_THROW):
  when 10 is static:
    const
      LV_INDEV_DEF_SCROLL_THROW* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:33:9
  else:
    let LV_INDEV_DEF_SCROLL_THROW* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:33:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_SCROLL_THROW" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_LONG_PRESS_TIME):
  when 400 is static:
    const
      LV_INDEV_DEF_LONG_PRESS_TIME* = 400 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:37:9
  else:
    let LV_INDEV_DEF_LONG_PRESS_TIME* = 400 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:37:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_LONG_PRESS_TIME" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_LONG_PRESS_REP_TIME):
  when 100 is static:
    const
      LV_INDEV_DEF_LONG_PRESS_REP_TIME* = 100 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:41:9
  else:
    let LV_INDEV_DEF_LONG_PRESS_REP_TIME* = 100 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:41:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_LONG_PRESS_REP_TIME" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_GESTURE_LIMIT):
  when 50 is static:
    const
      LV_INDEV_DEF_GESTURE_LIMIT* = 50 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:45:9
  else:
    let LV_INDEV_DEF_GESTURE_LIMIT* = 50 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:45:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_GESTURE_LIMIT" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_DEF_GESTURE_MIN_VELOCITY):
  when 3 is static:
    const
      LV_INDEV_DEF_GESTURE_MIN_VELOCITY* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:48:9
  else:
    let LV_INDEV_DEF_GESTURE_MIN_VELOCITY* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/hal/lv_hal_indev.h:48:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_DEF_GESTURE_MIN_VELOCITY" &
        " already exists, not redeclaring")
when not declared(LV_REFR_TASK_PRIO):
  when LV_TASK_PRIO_MID is typedesc:
    type
      LV_REFR_TASK_PRIO* = LV_TASK_PRIO_MID ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_refr.h:23:9
  else:
    when LV_TASK_PRIO_MID is static:
      const
        LV_REFR_TASK_PRIO* = LV_TASK_PRIO_MID ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_refr.h:23:9
    else:
      let LV_REFR_TASK_PRIO* = LV_TASK_PRIO_MID ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/core/lv_refr.h:23:9
else:
  static :
    hint("Declaration of " & "LV_REFR_TASK_PRIO" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_WAIT_CHAR_COUNT):
  when 3 is static:
    const
      LV_LABEL_WAIT_CHAR_COUNT* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:30:9
  else:
    let LV_LABEL_WAIT_CHAR_COUNT* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:30:9
else:
  static :
    hint("Declaration of " & "LV_LABEL_WAIT_CHAR_COUNT" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_DOT_NUM):
  when 3 is static:
    const
      LV_LABEL_DOT_NUM* = 3  ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:31:9
  else:
    let LV_LABEL_DOT_NUM* = 3 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:31:9
else:
  static :
    hint("Declaration of " & "LV_LABEL_DOT_NUM" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_POS_LAST):
  when 65535 is static:
    const
      LV_LABEL_POS_LAST* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:32:9
  else:
    let LV_LABEL_POS_LAST* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:32:9
else:
  static :
    hint("Declaration of " & "LV_LABEL_POS_LAST" &
        " already exists, not redeclaring")
when not declared(LV_LABEL_TEXT_SELECTION_OFF):
  when LV_DRAW_LABEL_NO_TXT_SEL is typedesc:
    type
      LV_LABEL_TEXT_SELECTION_OFF* = LV_DRAW_LABEL_NO_TXT_SEL ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:33:9
  else:
    when LV_DRAW_LABEL_NO_TXT_SEL is static:
      const
        LV_LABEL_TEXT_SELECTION_OFF* = LV_DRAW_LABEL_NO_TXT_SEL ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:33:9
    else:
      let LV_LABEL_TEXT_SELECTION_OFF* = LV_DRAW_LABEL_NO_TXT_SEL ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_label.h:33:9
else:
  static :
    hint("Declaration of " & "LV_LABEL_TEXT_SELECTION_OFF" &
        " already exists, not redeclaring")
when not declared(LV_TABLE_CELL_NONE):
  when 65535 is static:
    const
      LV_TABLE_CELL_NONE* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:31:9
  else:
    let LV_TABLE_CELL_NONE* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_table.h:31:9
else:
  static :
    hint("Declaration of " & "LV_TABLE_CELL_NONE" &
        " already exists, not redeclaring")
when not declared(LV_BTNMATRIX_BTN_NONE):
  when 65535 is static:
    const
      LV_BTNMATRIX_BTN_NONE* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:25:9
  else:
    let LV_BTNMATRIX_BTN_NONE* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_btnmatrix.h:25:9
else:
  static :
    hint("Declaration of " & "LV_BTNMATRIX_BTN_NONE" &
        " already exists, not redeclaring")
when not declared(LV_DROPDOWN_POS_LAST):
  when 65535 is static:
    const
      LV_DROPDOWN_POS_LAST* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_dropdown.h:31:9
  else:
    let LV_DROPDOWN_POS_LAST* = 65535 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_dropdown.h:31:9
else:
  static :
    hint("Declaration of " & "LV_DROPDOWN_POS_LAST" &
        " already exists, not redeclaring")
when not declared(LV_TEXTAREA_CURSOR_LAST):
  when 32767 is static:
    const
      LV_TEXTAREA_CURSOR_LAST* = 32767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_textarea.h:31:9
  else:
    let LV_TEXTAREA_CURSOR_LAST* = 32767 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_textarea.h:31:9
else:
  static :
    hint("Declaration of " & "LV_TEXTAREA_CURSOR_LAST" &
        " already exists, not redeclaring")
when not declared(internal_LV_SWITCH_KNOB_EXT_AREA_CORRECTION):
  when 2 is static:
    const
      internal_LV_SWITCH_KNOB_EXT_AREA_CORRECTION* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_switch.h:27:9
  else:
    let internal_LV_SWITCH_KNOB_EXT_AREA_CORRECTION* = 2 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/widgets/lv_switch.h:27:9
else:
  static :
    hint("Declaration of " & "internal_LV_SWITCH_KNOB_EXT_AREA_CORRECTION" &
        " already exists, not redeclaring")
when not declared(LV_NO_TASK_READY):
  when LV_NO_TIMER_READY is typedesc:
    type
      LV_NO_TASK_READY* = LV_NO_TIMER_READY ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:22:9
  else:
    when LV_NO_TIMER_READY is static:
      const
        LV_NO_TASK_READY* = LV_NO_TIMER_READY ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:22:9
    else:
      let LV_NO_TASK_READY* = LV_NO_TIMER_READY ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:22:9
else:
  static :
    hint("Declaration of " & "LV_NO_TASK_READY" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_STATE_REL):
  when LV_INDEV_STATE_RELEASED is typedesc:
    type
      LV_INDEV_STATE_REL* = LV_INDEV_STATE_RELEASED ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:23:9
  else:
    when LV_INDEV_STATE_RELEASED is static:
      const
        LV_INDEV_STATE_REL* = LV_INDEV_STATE_RELEASED ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:23:9
    else:
      let LV_INDEV_STATE_REL* = LV_INDEV_STATE_RELEASED ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:23:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_STATE_REL" &
        " already exists, not redeclaring")
when not declared(LV_INDEV_STATE_PR):
  when LV_INDEV_STATE_PRESSED is typedesc:
    type
      LV_INDEV_STATE_PR* = LV_INDEV_STATE_PRESSED ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:24:9
  else:
    when LV_INDEV_STATE_PRESSED is static:
      const
        LV_INDEV_STATE_PR* = LV_INDEV_STATE_PRESSED ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:24:9
    else:
      let LV_INDEV_STATE_PR* = LV_INDEV_STATE_PRESSED ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:24:9
else:
  static :
    hint("Declaration of " & "LV_INDEV_STATE_PR" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_SNAPABLE):
  when LV_OBJ_FLAG_SNAPPABLE is typedesc:
    type
      LV_OBJ_FLAG_SNAPABLE* = LV_OBJ_FLAG_SNAPPABLE ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:25:9
  else:
    when LV_OBJ_FLAG_SNAPPABLE is static:
      const
        LV_OBJ_FLAG_SNAPABLE* = LV_OBJ_FLAG_SNAPPABLE ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:25:9
    else:
      let LV_OBJ_FLAG_SNAPABLE* = LV_OBJ_FLAG_SNAPPABLE ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/lv_api_map.h:25:9
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_SNAPABLE" &
        " already exists, not redeclaring")
when not declared(LV_OBJ_FLAG_FLEX_IN_NEW_TRACK):
  when LV_OBJ_FLAG_LAYOUT_1 is typedesc:
    type
      LV_OBJ_FLAG_FLEX_IN_NEW_TRACK* = LV_OBJ_FLAG_LAYOUT_1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/flex/lv_flex.h:23:9
  else:
    when LV_OBJ_FLAG_LAYOUT_1 is static:
      const
        LV_OBJ_FLAG_FLEX_IN_NEW_TRACK* = LV_OBJ_FLAG_LAYOUT_1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/flex/lv_flex.h:23:9
    else:
      let LV_OBJ_FLAG_FLEX_IN_NEW_TRACK* = LV_OBJ_FLAG_LAYOUT_1 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/flex/lv_flex.h:23:9
else:
  static :
    hint("Declaration of " & "LV_OBJ_FLAG_FLEX_IN_NEW_TRACK" &
        " already exists, not redeclaring")
when not declared(LV_GRID_TEMPLATE_LAST):
  when LV_COORD_MAX is typedesc:
    type
      LV_GRID_TEMPLATE_LAST* = LV_COORD_MAX ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/grid/lv_grid.h:32:9
  else:
    when LV_COORD_MAX is static:
      const
        LV_GRID_TEMPLATE_LAST* = LV_COORD_MAX ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/grid/lv_grid.h:32:9
    else:
      let LV_GRID_TEMPLATE_LAST* = LV_COORD_MAX ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/layouts/grid/lv_grid.h:32:9
else:
  static :
    hint("Declaration of " & "LV_GRID_TEMPLATE_LAST" &
        " already exists, not redeclaring")
when not declared(INT16_MAX):
  when 32767 is static:
    const
      INT16_MAX* = 32767     ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/stdint.h:92:9
  else:
    let INT16_MAX* = 32767   ## Generated based on /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/stdint.h:92:9
else:
  static :
    hint("Declaration of " & "INT16_MAX" & " already exists, not redeclaring")
when not declared(LV_SPINBOX_MAX_DIGIT_COUNT):
  when 10 is static:
    const
      LV_SPINBOX_MAX_DIGIT_COUNT* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/spinbox/lv_spinbox.h:28:9
  else:
    let LV_SPINBOX_MAX_DIGIT_COUNT* = 10 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/spinbox/lv_spinbox.h:28:9
else:
  static :
    hint("Declaration of " & "LV_SPINBOX_MAX_DIGIT_COUNT" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_cursor_pos):
  proc lv_spinbox_set_cursor_pos*(obj: ptr lv_obj_t_570426883; pos: uint8): void {.
      cdecl, importc: "lv_spinbox_set_cursor_pos".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_cursor_pos" &
        " already exists, not redeclaring")
when not declared(LV_LED_BRIGHT_MIN):
  when 80 is static:
    const
      LV_LED_BRIGHT_MIN* = 80 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:26:10
  else:
    let LV_LED_BRIGHT_MIN* = 80 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:26:10
else:
  static :
    hint("Declaration of " & "LV_LED_BRIGHT_MIN" &
        " already exists, not redeclaring")
when not declared(LV_LED_BRIGHT_MAX):
  when 255 is static:
    const
      LV_LED_BRIGHT_MAX* = 255 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:31:10
  else:
    let LV_LED_BRIGHT_MAX* = 255 ## Generated based on /Volumes/Data/scott/src/blueboard/icaptain/vendor/lvgl/src/extra/widgets/led/lv_led.h:31:10
else:
  static :
    hint("Declaration of " & "LV_LED_BRIGHT_MAX" &
        " already exists, not redeclaring")
when not declared(lv_tick_inc):
  proc lv_tick_inc*(tick_period: uint32): void {.cdecl, importc: "lv_tick_inc".}
else:
  static :
    hint("Declaration of " & "lv_tick_inc" & " already exists, not redeclaring")
when not declared(lv_tick_get):
  proc lv_tick_get*(): uint32 {.cdecl, importc: "lv_tick_get".}
else:
  static :
    hint("Declaration of " & "lv_tick_get" & " already exists, not redeclaring")
when not declared(lv_tick_elaps):
  proc lv_tick_elaps*(prev_tick: uint32): uint32 {.cdecl,
      importc: "lv_tick_elaps".}
else:
  static :
    hint("Declaration of " & "lv_tick_elaps" &
        " already exists, not redeclaring")
when not declared(internal_lv_timer_core_init):
  proc internal_lv_timer_core_init*(): void {.cdecl,
      importc: "_lv_timer_core_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_timer_core_init" &
        " already exists, not redeclaring")
when not declared(lv_timer_handler):
  proc lv_timer_handler*(): uint32 {.cdecl, importc: "lv_timer_handler".}
else:
  static :
    hint("Declaration of " & "lv_timer_handler" &
        " already exists, not redeclaring")
when not declared(lv_timer_create_basic):
  proc lv_timer_create_basic*(): ptr lv_timer_t_570426419 {.cdecl,
      importc: "lv_timer_create_basic".}
else:
  static :
    hint("Declaration of " & "lv_timer_create_basic" &
        " already exists, not redeclaring")
when not declared(lv_timer_create):
  proc lv_timer_create*(timer_xcb: lv_timer_cb_t_570426415; period: uint32;
                        user_data: pointer): ptr lv_timer_t_570426419 {.cdecl,
      importc: "lv_timer_create".}
else:
  static :
    hint("Declaration of " & "lv_timer_create" &
        " already exists, not redeclaring")
when not declared(lv_timer_del):
  proc lv_timer_del*(timer: ptr lv_timer_t_570426419): void {.cdecl,
      importc: "lv_timer_del".}
else:
  static :
    hint("Declaration of " & "lv_timer_del" & " already exists, not redeclaring")
when not declared(lv_timer_pause):
  proc lv_timer_pause*(timer: ptr lv_timer_t_570426419): void {.cdecl,
      importc: "lv_timer_pause".}
else:
  static :
    hint("Declaration of " & "lv_timer_pause" &
        " already exists, not redeclaring")
when not declared(lv_timer_resume):
  proc lv_timer_resume*(timer: ptr lv_timer_t_570426419): void {.cdecl,
      importc: "lv_timer_resume".}
else:
  static :
    hint("Declaration of " & "lv_timer_resume" &
        " already exists, not redeclaring")
when not declared(lv_timer_set_cb):
  proc lv_timer_set_cb*(timer: ptr lv_timer_t_570426419; timer_cb: lv_timer_cb_t_570426415): void {.
      cdecl, importc: "lv_timer_set_cb".}
else:
  static :
    hint("Declaration of " & "lv_timer_set_cb" &
        " already exists, not redeclaring")
when not declared(lv_timer_set_period):
  proc lv_timer_set_period*(timer: ptr lv_timer_t_570426419; period: uint32): void {.
      cdecl, importc: "lv_timer_set_period".}
else:
  static :
    hint("Declaration of " & "lv_timer_set_period" &
        " already exists, not redeclaring")
when not declared(lv_timer_ready):
  proc lv_timer_ready*(timer: ptr lv_timer_t_570426419): void {.cdecl,
      importc: "lv_timer_ready".}
else:
  static :
    hint("Declaration of " & "lv_timer_ready" &
        " already exists, not redeclaring")
when not declared(lv_timer_set_repeat_count):
  proc lv_timer_set_repeat_count*(timer: ptr lv_timer_t_570426419;
                                  repeat_count: int32): void {.cdecl,
      importc: "lv_timer_set_repeat_count".}
else:
  static :
    hint("Declaration of " & "lv_timer_set_repeat_count" &
        " already exists, not redeclaring")
when not declared(lv_timer_reset):
  proc lv_timer_reset*(timer: ptr lv_timer_t_570426419): void {.cdecl,
      importc: "lv_timer_reset".}
else:
  static :
    hint("Declaration of " & "lv_timer_reset" &
        " already exists, not redeclaring")
when not declared(lv_timer_enable):
  proc lv_timer_enable*(en: bool): void {.cdecl, importc: "lv_timer_enable".}
else:
  static :
    hint("Declaration of " & "lv_timer_enable" &
        " already exists, not redeclaring")
when not declared(lv_timer_get_idle):
  proc lv_timer_get_idle*(): uint8 {.cdecl, importc: "lv_timer_get_idle".}
else:
  static :
    hint("Declaration of " & "lv_timer_get_idle" &
        " already exists, not redeclaring")
when not declared(lv_timer_get_next):
  proc lv_timer_get_next*(timer: ptr lv_timer_t_570426419): ptr lv_timer_t_570426419 {.
      cdecl, importc: "lv_timer_get_next".}
else:
  static :
    hint("Declaration of " & "lv_timer_get_next" &
        " already exists, not redeclaring")
when not declared(lv_trigo_sin):
  proc lv_trigo_sin*(angle: int16): int16 {.cdecl, importc: "lv_trigo_sin".}
else:
  static :
    hint("Declaration of " & "lv_trigo_sin" & " already exists, not redeclaring")
when not declared(lv_bezier3):
  proc lv_bezier3*(t: uint32; u0: uint32; u1: uint32; u2: uint32; u3: uint32): uint32 {.
      cdecl, importc: "lv_bezier3".}
else:
  static :
    hint("Declaration of " & "lv_bezier3" & " already exists, not redeclaring")
when not declared(lv_atan2):
  proc lv_atan2*(x: cint; y: cint): uint16 {.cdecl, importc: "lv_atan2".}
else:
  static :
    hint("Declaration of " & "lv_atan2" & " already exists, not redeclaring")
when not declared(lv_sqrt):
  proc lv_sqrt*(x: uint32; q: ptr lv_sqrt_res_t_570426423; mask: uint32): void {.
      cdecl, importc: "lv_sqrt".}
else:
  static :
    hint("Declaration of " & "lv_sqrt" & " already exists, not redeclaring")
when not declared(lv_pow):
  proc lv_pow*(base: int64; exp: int8): int64 {.cdecl, importc: "lv_pow".}
else:
  static :
    hint("Declaration of " & "lv_pow" & " already exists, not redeclaring")
when not declared(lv_map):
  proc lv_map*(x: int32; min_in: int32; max_in: int32; min_out: int32;
               max_out: int32): int32 {.cdecl, importc: "lv_map".}
else:
  static :
    hint("Declaration of " & "lv_map" & " already exists, not redeclaring")
when not declared(lv_rand):
  proc lv_rand*(min: uint32; max: uint32): uint32 {.cdecl, importc: "lv_rand".}
else:
  static :
    hint("Declaration of " & "lv_rand" & " already exists, not redeclaring")
when not declared(lv_mem_init):
  proc lv_mem_init*(): void {.cdecl, importc: "lv_mem_init".}
else:
  static :
    hint("Declaration of " & "lv_mem_init" & " already exists, not redeclaring")
when not declared(lv_mem_deinit):
  proc lv_mem_deinit*(): void {.cdecl, importc: "lv_mem_deinit".}
else:
  static :
    hint("Declaration of " & "lv_mem_deinit" &
        " already exists, not redeclaring")
when not declared(lv_mem_alloc):
  proc lv_mem_alloc*(size: csize_t): pointer {.cdecl, importc: "lv_mem_alloc".}
else:
  static :
    hint("Declaration of " & "lv_mem_alloc" & " already exists, not redeclaring")
when not declared(lv_mem_free):
  proc lv_mem_free*(data: pointer): void {.cdecl, importc: "lv_mem_free".}
else:
  static :
    hint("Declaration of " & "lv_mem_free" & " already exists, not redeclaring")
when not declared(lv_mem_realloc):
  proc lv_mem_realloc*(data_p: pointer; new_size: csize_t): pointer {.cdecl,
      importc: "lv_mem_realloc".}
else:
  static :
    hint("Declaration of " & "lv_mem_realloc" &
        " already exists, not redeclaring")
when not declared(lv_mem_test):
  proc lv_mem_test*(): lv_res_t_570426407 {.cdecl, importc: "lv_mem_test".}
else:
  static :
    hint("Declaration of " & "lv_mem_test" & " already exists, not redeclaring")
when not declared(lv_mem_monitor):
  proc lv_mem_monitor*(mon_p: ptr lv_mem_monitor_t_570426427): void {.cdecl,
      importc: "lv_mem_monitor".}
else:
  static :
    hint("Declaration of " & "lv_mem_monitor" &
        " already exists, not redeclaring")
when not declared(lv_mem_buf_get):
  proc lv_mem_buf_get*(size: uint32): pointer {.cdecl, importc: "lv_mem_buf_get".}
else:
  static :
    hint("Declaration of " & "lv_mem_buf_get" &
        " already exists, not redeclaring")
when not declared(lv_mem_buf_release):
  proc lv_mem_buf_release*(p: pointer): void {.cdecl,
      importc: "lv_mem_buf_release".}
else:
  static :
    hint("Declaration of " & "lv_mem_buf_release" &
        " already exists, not redeclaring")
when not declared(lv_mem_buf_free_all):
  proc lv_mem_buf_free_all*(): void {.cdecl, importc: "lv_mem_buf_free_all".}
else:
  static :
    hint("Declaration of " & "lv_mem_buf_free_all" &
        " already exists, not redeclaring")
when not declared(lv_memcpy):
  proc lv_memcpy*(dst: pointer; src: pointer; len: csize_t): pointer {.cdecl,
      importc: "lv_memcpy".}
else:
  static :
    hint("Declaration of " & "lv_memcpy" & " already exists, not redeclaring")
when not declared(lv_memset):
  proc lv_memset*(dst: pointer; v: uint8; len: csize_t): void {.cdecl,
      importc: "lv_memset".}
else:
  static :
    hint("Declaration of " & "lv_memset" & " already exists, not redeclaring")
when not declared(lv_memset_00):
  proc lv_memset_00*(dst: pointer; len: csize_t): void {.cdecl,
      importc: "lv_memset_00".}
else:
  static :
    hint("Declaration of " & "lv_memset_00" & " already exists, not redeclaring")
when not declared(lv_memset_ff):
  proc lv_memset_ff*(dst: pointer; len: csize_t): void {.cdecl,
      importc: "lv_memset_ff".}
else:
  static :
    hint("Declaration of " & "lv_memset_ff" & " already exists, not redeclaring")
when not declared(lv_async_call):
  proc lv_async_call*(async_xcb: lv_async_cb_t_570426435; user_data: pointer): lv_res_t_570426407 {.
      cdecl, importc: "lv_async_call".}
else:
  static :
    hint("Declaration of " & "lv_async_call" &
        " already exists, not redeclaring")
when not declared(lv_async_call_cancel):
  proc lv_async_call_cancel*(async_xcb: lv_async_cb_t_570426435;
                             user_data: pointer): lv_res_t_570426407 {.cdecl,
      importc: "lv_async_call_cancel".}
else:
  static :
    hint("Declaration of " & "lv_async_call_cancel" &
        " already exists, not redeclaring")
when not declared(internal_lv_anim_core_init):
  proc internal_lv_anim_core_init*(): void {.cdecl,
      importc: "_lv_anim_core_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_anim_core_init" &
        " already exists, not redeclaring")
when not declared(lv_anim_init):
  proc lv_anim_init*(a: ptr lv_anim_t_570426457): void {.cdecl,
      importc: "lv_anim_init".}
else:
  static :
    hint("Declaration of " & "lv_anim_init" & " already exists, not redeclaring")
when not declared(lv_anim_start):
  proc lv_anim_start*(a: ptr lv_anim_t_570426457): ptr lv_anim_t_570426457 {.
      cdecl, importc: "lv_anim_start".}
else:
  static :
    hint("Declaration of " & "lv_anim_start" &
        " already exists, not redeclaring")
when not declared(lv_anim_get_playtime):
  proc lv_anim_get_playtime*(a: ptr lv_anim_t_570426457): uint32 {.cdecl,
      importc: "lv_anim_get_playtime".}
else:
  static :
    hint("Declaration of " & "lv_anim_get_playtime" &
        " already exists, not redeclaring")
when not declared(lv_anim_del):
  proc lv_anim_del*(var_arg: pointer; exec_cb: lv_anim_exec_xcb_t_570426445): bool {.
      cdecl, importc: "lv_anim_del".}
else:
  static :
    hint("Declaration of " & "lv_anim_del" & " already exists, not redeclaring")
when not declared(lv_anim_del_all):
  proc lv_anim_del_all*(): void {.cdecl, importc: "lv_anim_del_all".}
else:
  static :
    hint("Declaration of " & "lv_anim_del_all" &
        " already exists, not redeclaring")
when not declared(lv_anim_get):
  proc lv_anim_get*(var_arg: pointer; exec_cb: lv_anim_exec_xcb_t_570426445): ptr lv_anim_t_570426457 {.
      cdecl, importc: "lv_anim_get".}
else:
  static :
    hint("Declaration of " & "lv_anim_get" & " already exists, not redeclaring")
when not declared(lv_anim_get_timer):
  proc lv_anim_get_timer*(): ptr struct_lv_timer_t_570426417 {.cdecl,
      importc: "lv_anim_get_timer".}
else:
  static :
    hint("Declaration of " & "lv_anim_get_timer" &
        " already exists, not redeclaring")
when not declared(lv_anim_count_running):
  proc lv_anim_count_running*(): uint16 {.cdecl,
      importc: "lv_anim_count_running".}
else:
  static :
    hint("Declaration of " & "lv_anim_count_running" &
        " already exists, not redeclaring")
when not declared(lv_anim_speed_to_time):
  proc lv_anim_speed_to_time*(speed: uint32; start: int32; end_arg: int32): uint32 {.
      cdecl, importc: "lv_anim_speed_to_time".}
else:
  static :
    hint("Declaration of " & "lv_anim_speed_to_time" &
        " already exists, not redeclaring")
when not declared(lv_anim_refr_now):
  proc lv_anim_refr_now*(): void {.cdecl, importc: "lv_anim_refr_now".}
else:
  static :
    hint("Declaration of " & "lv_anim_refr_now" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_linear):
  proc lv_anim_path_linear*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_linear".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_linear" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_ease_in):
  proc lv_anim_path_ease_in*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_ease_in".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_ease_in" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_ease_out):
  proc lv_anim_path_ease_out*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_ease_out".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_ease_out" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_ease_in_out):
  proc lv_anim_path_ease_in_out*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_ease_in_out".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_ease_in_out" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_overshoot):
  proc lv_anim_path_overshoot*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_overshoot".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_overshoot" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_bounce):
  proc lv_anim_path_bounce*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_bounce".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_bounce" &
        " already exists, not redeclaring")
when not declared(lv_anim_path_step):
  proc lv_anim_path_step*(a: ptr lv_anim_t_570426457): int32 {.cdecl,
      importc: "lv_anim_path_step".}
else:
  static :
    hint("Declaration of " & "lv_anim_path_step" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_create):
  proc lv_anim_timeline_create*(): ptr lv_anim_timeline_t_570426459 {.cdecl,
      importc: "lv_anim_timeline_create".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_create" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_del):
  proc lv_anim_timeline_del*(at: ptr lv_anim_timeline_t_570426459): void {.
      cdecl, importc: "lv_anim_timeline_del".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_del" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_add):
  proc lv_anim_timeline_add*(at: ptr lv_anim_timeline_t_570426459;
                             start_time: uint32; a: ptr lv_anim_t_570426457): void {.
      cdecl, importc: "lv_anim_timeline_add".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_add" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_start):
  proc lv_anim_timeline_start*(at: ptr lv_anim_timeline_t_570426459): uint32 {.
      cdecl, importc: "lv_anim_timeline_start".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_start" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_stop):
  proc lv_anim_timeline_stop*(at: ptr lv_anim_timeline_t_570426459): void {.
      cdecl, importc: "lv_anim_timeline_stop".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_stop" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_set_reverse):
  proc lv_anim_timeline_set_reverse*(at: ptr lv_anim_timeline_t_570426459;
                                     reverse: bool): void {.cdecl,
      importc: "lv_anim_timeline_set_reverse".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_set_reverse" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_set_progress):
  proc lv_anim_timeline_set_progress*(at: ptr lv_anim_timeline_t_570426459;
                                      progress: uint16): void {.cdecl,
      importc: "lv_anim_timeline_set_progress".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_set_progress" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_get_playtime):
  proc lv_anim_timeline_get_playtime*(at: ptr lv_anim_timeline_t_570426459): uint32 {.
      cdecl, importc: "lv_anim_timeline_get_playtime".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_get_playtime" &
        " already exists, not redeclaring")
when not declared(lv_anim_timeline_get_reverse):
  proc lv_anim_timeline_get_reverse*(at: ptr lv_anim_timeline_t_570426459): bool {.
      cdecl, importc: "lv_anim_timeline_get_reverse".}
else:
  static :
    hint("Declaration of " & "lv_anim_timeline_get_reverse" &
        " already exists, not redeclaring")
when not declared(lv_snprintf):
  proc lv_snprintf*(buffer: cstring; count: csize_t; format: cstring): cint {.
      cdecl, varargs, importc: "lv_snprintf".}
else:
  static :
    hint("Declaration of " & "lv_snprintf" & " already exists, not redeclaring")
when not declared(lv_vsnprintf):
  proc lv_vsnprintf*(buffer: cstring; count: csize_t; format: cstring): cint {.
      cdecl, varargs, importc: "lv_vsnprintf".}
else:
  static :
    hint("Declaration of " & "lv_vsnprintf" & " already exists, not redeclaring")
when not declared(lv_area_set):
  proc lv_area_set*(area_p: ptr lv_area_t_570426475; x1: lv_coord_t_570426467;
                    y1: lv_coord_t_570426467; x2: lv_coord_t_570426467;
                    y2: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_area_set".}
else:
  static :
    hint("Declaration of " & "lv_area_set" & " already exists, not redeclaring")
when not declared(lv_area_set_width):
  proc lv_area_set_width*(area_p: ptr lv_area_t_570426475; w: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_area_set_width".}
else:
  static :
    hint("Declaration of " & "lv_area_set_width" &
        " already exists, not redeclaring")
when not declared(lv_area_set_height):
  proc lv_area_set_height*(area_p: ptr lv_area_t_570426475; h: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_area_set_height".}
else:
  static :
    hint("Declaration of " & "lv_area_set_height" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_set_pos):
  proc internal_lv_area_set_pos*(area_p: ptr lv_area_t_570426475; x: lv_coord_t_570426467;
                                 y: lv_coord_t_570426467): void {.cdecl,
      importc: "_lv_area_set_pos".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_set_pos" &
        " already exists, not redeclaring")
when not declared(lv_area_get_size):
  proc lv_area_get_size*(area_p: ptr lv_area_t_570426475): uint32 {.cdecl,
      importc: "lv_area_get_size".}
else:
  static :
    hint("Declaration of " & "lv_area_get_size" &
        " already exists, not redeclaring")
when not declared(lv_area_increase):
  proc lv_area_increase*(area: ptr lv_area_t_570426475; w_extra: lv_coord_t_570426467;
                         h_extra: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_area_increase".}
else:
  static :
    hint("Declaration of " & "lv_area_increase" &
        " already exists, not redeclaring")
when not declared(lv_area_move):
  proc lv_area_move*(area: ptr lv_area_t_570426475; x_ofs: lv_coord_t_570426467;
                     y_ofs: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_area_move".}
else:
  static :
    hint("Declaration of " & "lv_area_move" & " already exists, not redeclaring")
when not declared(internal_lv_area_intersect):
  proc internal_lv_area_intersect*(res_p: ptr lv_area_t_570426475;
                                   a1_p: ptr lv_area_t_570426475;
                                   a2_p: ptr lv_area_t_570426475): bool {.cdecl,
      importc: "_lv_area_intersect".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_intersect" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_diff):
  proc internal_lv_area_diff*(res_p: ptr lv_area_t_570426475;
                              a1_p: ptr lv_area_t_570426475; a2_p: ptr lv_area_t_570426475): int8 {.
      cdecl, importc: "_lv_area_diff".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_diff" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_join):
  proc internal_lv_area_join*(a_res_p: ptr lv_area_t_570426475;
                              a1_p: ptr lv_area_t_570426475; a2_p: ptr lv_area_t_570426475): void {.
      cdecl, importc: "_lv_area_join".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_join" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_is_point_on):
  proc internal_lv_area_is_point_on*(a_p: ptr lv_area_t_570426475;
                                     p_p: ptr lv_point_t_570426471;
                                     radius: lv_coord_t_570426467): bool {.
      cdecl, importc: "_lv_area_is_point_on".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_is_point_on" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_is_on):
  proc internal_lv_area_is_on*(a1_p: ptr lv_area_t_570426475;
                               a2_p: ptr lv_area_t_570426475): bool {.cdecl,
      importc: "_lv_area_is_on".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_is_on" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_is_in):
  proc internal_lv_area_is_in*(ain_p: ptr lv_area_t_570426475;
                               aholder_p: ptr lv_area_t_570426475;
                               radius: lv_coord_t_570426467): bool {.cdecl,
      importc: "_lv_area_is_in".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_is_in" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_is_out):
  proc internal_lv_area_is_out*(aout_p: ptr lv_area_t_570426475;
                                aholder_p: ptr lv_area_t_570426475;
                                radius: lv_coord_t_570426467): bool {.cdecl,
      importc: "_lv_area_is_out".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_is_out" &
        " already exists, not redeclaring")
when not declared(internal_lv_area_is_equal):
  proc internal_lv_area_is_equal*(a: ptr lv_area_t_570426475; b: ptr lv_area_t_570426475): bool {.
      cdecl, importc: "_lv_area_is_equal".}
else:
  static :
    hint("Declaration of " & "internal_lv_area_is_equal" &
        " already exists, not redeclaring")
when not declared(lv_area_align):
  proc lv_area_align*(base: ptr lv_area_t_570426475; to_align: ptr lv_area_t_570426475;
                      align: lv_align_t_570426477; ofs_x: lv_coord_t_570426467;
                      ofs_y: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_area_align".}
else:
  static :
    hint("Declaration of " & "lv_area_align" &
        " already exists, not redeclaring")
when not declared(lv_point_transform):
  proc lv_point_transform*(p: ptr lv_point_t_570426471; angle: int32;
                           zoom: int32; pivot: ptr lv_point_t_570426471): void {.
      cdecl, importc: "lv_point_transform".}
else:
  static :
    hint("Declaration of " & "lv_point_transform" &
        " already exists, not redeclaring")
when not declared(lv_font_get_glyph_bitmap):
  proc lv_font_get_glyph_bitmap*(font_p: ptr lv_font_t_570426497; letter: uint32): ptr uint8 {.
      cdecl, importc: "lv_font_get_glyph_bitmap".}
else:
  static :
    hint("Declaration of " & "lv_font_get_glyph_bitmap" &
        " already exists, not redeclaring")
when not declared(lv_font_get_glyph_dsc):
  proc lv_font_get_glyph_dsc*(font_p: ptr lv_font_t_570426497;
                              dsc_out: ptr lv_font_glyph_dsc_t_570426493;
                              letter: uint32; letter_next: uint32): bool {.
      cdecl, importc: "lv_font_get_glyph_dsc".}
else:
  static :
    hint("Declaration of " & "lv_font_get_glyph_dsc" &
        " already exists, not redeclaring")
when not declared(lv_font_get_glyph_width):
  proc lv_font_get_glyph_width*(font: ptr lv_font_t_570426497; letter: uint32;
                                letter_next: uint32): uint16 {.cdecl,
      importc: "lv_font_get_glyph_width".}
else:
  static :
    hint("Declaration of " & "lv_font_get_glyph_width" &
        " already exists, not redeclaring")
when not declared(lv_font_montserrat_14):
  var lv_font_montserrat_14* {.importc: "lv_font_montserrat_14".}: lv_font_t_570426497
else:
  static :
    hint("Declaration of " & "lv_font_montserrat_14" &
        " already exists, not redeclaring")
when not declared(lv_color_fill):
  proc lv_color_fill*(buf: ptr lv_color_t_570426405; color: lv_color_t_570426405;
                      px_num: uint32): void {.cdecl, importc: "lv_color_fill".}
else:
  static :
    hint("Declaration of " & "lv_color_fill" &
        " already exists, not redeclaring")
when not declared(lv_color_lighten):
  proc lv_color_lighten*(c: lv_color_t_570426405; lvl: lv_opa_t_570426521): lv_color_t_570426405 {.
      cdecl, importc: "lv_color_lighten".}
else:
  static :
    hint("Declaration of " & "lv_color_lighten" &
        " already exists, not redeclaring")
when not declared(lv_color_darken):
  proc lv_color_darken*(c: lv_color_t_570426405; lvl: lv_opa_t_570426521): lv_color_t_570426405 {.
      cdecl, importc: "lv_color_darken".}
else:
  static :
    hint("Declaration of " & "lv_color_darken" &
        " already exists, not redeclaring")
when not declared(lv_color_change_lightness):
  proc lv_color_change_lightness*(c: lv_color_t_570426405; lvl: lv_opa_t_570426521): lv_color_t_570426405 {.
      cdecl, importc: "lv_color_change_lightness".}
else:
  static :
    hint("Declaration of " & "lv_color_change_lightness" &
        " already exists, not redeclaring")
when not declared(lv_color_hsv_to_rgb):
  proc lv_color_hsv_to_rgb*(h: uint16; s: uint8; v: uint8): lv_color_t_570426405 {.
      cdecl, importc: "lv_color_hsv_to_rgb".}
else:
  static :
    hint("Declaration of " & "lv_color_hsv_to_rgb" &
        " already exists, not redeclaring")
when not declared(lv_color_rgb_to_hsv):
  proc lv_color_rgb_to_hsv*(r8: uint8; g8: uint8; b8: uint8): lv_color_hsv_t_570426519 {.
      cdecl, importc: "lv_color_rgb_to_hsv".}
else:
  static :
    hint("Declaration of " & "lv_color_rgb_to_hsv" &
        " already exists, not redeclaring")
when not declared(lv_color_to_hsv):
  proc lv_color_to_hsv*(color: lv_color_t_570426405): lv_color_hsv_t_570426519 {.
      cdecl, importc: "lv_color_to_hsv".}
else:
  static :
    hint("Declaration of " & "lv_color_to_hsv" &
        " already exists, not redeclaring")
when not declared(lv_palette_main):
  proc lv_palette_main*(p: lv_palette_t_570426531): lv_color_t_570426405 {.
      cdecl, importc: "lv_palette_main".}
else:
  static :
    hint("Declaration of " & "lv_palette_main" &
        " already exists, not redeclaring")
when not declared(lv_palette_lighten):
  proc lv_palette_lighten*(p: lv_palette_t_570426531; lvl: uint8): lv_color_t_570426405 {.
      cdecl, importc: "lv_palette_lighten".}
else:
  static :
    hint("Declaration of " & "lv_palette_lighten" &
        " already exists, not redeclaring")
when not declared(lv_palette_darken):
  proc lv_palette_darken*(p: lv_palette_t_570426531; lvl: uint8): lv_color_t_570426405 {.
      cdecl, importc: "lv_palette_darken".}
else:
  static :
    hint("Declaration of " & "lv_palette_darken" &
        " already exists, not redeclaring")
when not declared(lv_txt_get_size):
  proc lv_txt_get_size*(size_res: ptr lv_point_t_570426471; text: cstring;
                        font: ptr lv_font_t_570426497; letter_space: lv_coord_t_570426467;
                        line_space: lv_coord_t_570426467; max_width: lv_coord_t_570426467;
                        flag: lv_text_flag_t_570426533): void {.cdecl,
      importc: "lv_txt_get_size".}
else:
  static :
    hint("Declaration of " & "lv_txt_get_size" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_get_next_line):
  proc internal_lv_txt_get_next_line*(txt: cstring; font: ptr lv_font_t_570426497;
                                      letter_space: lv_coord_t_570426467;
                                      max_width: lv_coord_t_570426467;
                                      used_width: ptr lv_coord_t_570426467;
                                      flag: lv_text_flag_t_570426533): uint32 {.
      cdecl, importc: "_lv_txt_get_next_line".}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_get_next_line" &
        " already exists, not redeclaring")
when not declared(lv_txt_get_width):
  proc lv_txt_get_width*(txt: cstring; length: uint32; font: ptr lv_font_t_570426497;
                         letter_space: lv_coord_t_570426467;
                         flag: lv_text_flag_t_570426533): lv_coord_t_570426467 {.
      cdecl, importc: "lv_txt_get_width".}
else:
  static :
    hint("Declaration of " & "lv_txt_get_width" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_is_cmd):
  proc internal_lv_txt_is_cmd*(state: ptr lv_text_cmd_state_t_570426535;
                               c: uint32): bool {.cdecl,
      importc: "_lv_txt_is_cmd".}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_is_cmd" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_ins):
  proc internal_lv_txt_ins*(txt_buf: cstring; pos: uint32; ins_txt: cstring): void {.
      cdecl, importc: "_lv_txt_ins".}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_ins" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_cut):
  proc internal_lv_txt_cut*(txt: cstring; pos: uint32; len: uint32): void {.
      cdecl, importc: "_lv_txt_cut".}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_cut" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_set_text_vfmt):
  proc internal_lv_txt_set_text_vfmt*(fmt: cstring): cstring {.cdecl, varargs,
      importc: "_lv_txt_set_text_vfmt".}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_set_text_vfmt" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_letter_next_2):
  proc internal_lv_txt_encoded_letter_next_2*(txt: cstring; letter: ptr uint32;
      letter_next: ptr uint32; ofs: ptr uint32): void {.cdecl,
      importc: "_lv_txt_encoded_letter_next_2".}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_letter_next_2" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_size):
  var internal_lv_txt_encoded_size* {.importc: "_lv_txt_encoded_size".}: proc (
      a0: cstring): uint8 {.cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_size" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_unicode_to_encoded):
  var internal_lv_txt_unicode_to_encoded*
      {.importc: "_lv_txt_unicode_to_encoded".}: proc (a0: uint32): uint32 {.
      cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_unicode_to_encoded" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_conv_wc):
  var internal_lv_txt_encoded_conv_wc* {.importc: "_lv_txt_encoded_conv_wc".}: proc (
      a0: uint32): uint32 {.cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_conv_wc" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_next):
  var internal_lv_txt_encoded_next* {.importc: "_lv_txt_encoded_next".}: proc (
      a0: cstring; a1: ptr uint32): uint32 {.cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_next" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_prev):
  var internal_lv_txt_encoded_prev* {.importc: "_lv_txt_encoded_prev".}: proc (
      a0: cstring; a1: ptr uint32): uint32 {.cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_prev" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_get_byte_id):
  var internal_lv_txt_encoded_get_byte_id*
      {.importc: "_lv_txt_encoded_get_byte_id".}: proc (a0: cstring; a1: uint32): uint32 {.
      cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_get_byte_id" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_encoded_get_char_id):
  var internal_lv_txt_encoded_get_char_id*
      {.importc: "_lv_txt_encoded_get_char_id".}: proc (a0: cstring; a1: uint32): uint32 {.
      cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_encoded_get_char_id" &
        " already exists, not redeclaring")
when not declared(internal_lv_txt_get_encoded_length):
  var internal_lv_txt_get_encoded_length*
      {.importc: "_lv_txt_get_encoded_length".}: proc (a0: cstring): uint32 {.
      cdecl.}
else:
  static :
    hint("Declaration of " & "internal_lv_txt_get_encoded_length" &
        " already exists, not redeclaring")
when not declared(lv_style_init):
  proc lv_style_init*(style: ptr lv_style_t_570426579): void {.cdecl,
      importc: "lv_style_init".}
else:
  static :
    hint("Declaration of " & "lv_style_init" &
        " already exists, not redeclaring")
when not declared(lv_style_reset):
  proc lv_style_reset*(style: ptr lv_style_t_570426579): void {.cdecl,
      importc: "lv_style_reset".}
else:
  static :
    hint("Declaration of " & "lv_style_reset" &
        " already exists, not redeclaring")
when not declared(lv_style_register_prop):
  proc lv_style_register_prop*(flag: uint8): lv_style_prop_t_570426565 {.cdecl,
      importc: "lv_style_register_prop".}
else:
  static :
    hint("Declaration of " & "lv_style_register_prop" &
        " already exists, not redeclaring")
when not declared(lv_style_get_num_custom_props):
  proc lv_style_get_num_custom_props*(): lv_style_prop_t_570426565 {.cdecl,
      importc: "lv_style_get_num_custom_props".}
else:
  static :
    hint("Declaration of " & "lv_style_get_num_custom_props" &
        " already exists, not redeclaring")
when not declared(lv_style_remove_prop):
  proc lv_style_remove_prop*(style: ptr lv_style_t_570426579;
                             prop: lv_style_prop_t_570426565): bool {.cdecl,
      importc: "lv_style_remove_prop".}
else:
  static :
    hint("Declaration of " & "lv_style_remove_prop" &
        " already exists, not redeclaring")
when not declared(lv_style_set_prop):
  proc lv_style_set_prop*(style: ptr lv_style_t_570426579;
                          prop: lv_style_prop_t_570426565;
                          value: lv_style_value_t_570426561): void {.cdecl,
      importc: "lv_style_set_prop".}
else:
  static :
    hint("Declaration of " & "lv_style_set_prop" &
        " already exists, not redeclaring")
when not declared(lv_style_set_prop_meta):
  proc lv_style_set_prop_meta*(style: ptr lv_style_t_570426579;
                               prop: lv_style_prop_t_570426565; meta: uint16): void {.
      cdecl, importc: "lv_style_set_prop_meta".}
else:
  static :
    hint("Declaration of " & "lv_style_set_prop_meta" &
        " already exists, not redeclaring")
when not declared(lv_style_get_prop):
  proc lv_style_get_prop*(style: ptr lv_style_t_570426579;
                          prop: lv_style_prop_t_570426565;
                          value: ptr lv_style_value_t_570426561): lv_style_res_t_570426567 {.
      cdecl, importc: "lv_style_get_prop".}
else:
  static :
    hint("Declaration of " & "lv_style_get_prop" &
        " already exists, not redeclaring")
when not declared(lv_style_transition_dsc_init):
  proc lv_style_transition_dsc_init*(tr: ptr lv_style_transition_dsc_t_570426571;
      props: ptr UncheckedArray[lv_style_prop_t_570426565];
                                     path_cb: lv_anim_path_cb_t_570426441;
                                     time: uint32; delay: uint32;
                                     user_data: pointer): void {.cdecl,
      importc: "lv_style_transition_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_style_transition_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_style_prop_get_default):
  proc lv_style_prop_get_default*(prop: lv_style_prop_t_570426565): lv_style_value_t_570426561 {.
      cdecl, importc: "lv_style_prop_get_default".}
else:
  static :
    hint("Declaration of " & "lv_style_prop_get_default" &
        " already exists, not redeclaring")
when not declared(lv_style_is_empty):
  proc lv_style_is_empty*(style: ptr lv_style_t_570426579): bool {.cdecl,
      importc: "lv_style_is_empty".}
else:
  static :
    hint("Declaration of " & "lv_style_is_empty" &
        " already exists, not redeclaring")
when not declared(internal_lv_style_get_prop_group):
  proc internal_lv_style_get_prop_group*(prop: lv_style_prop_t_570426565): uint8 {.
      cdecl, importc: "_lv_style_get_prop_group".}
else:
  static :
    hint("Declaration of " & "internal_lv_style_get_prop_group" &
        " already exists, not redeclaring")
when not declared(internal_lv_style_prop_lookup_flags):
  proc internal_lv_style_prop_lookup_flags*(prop: lv_style_prop_t_570426565): uint8 {.
      cdecl, importc: "_lv_style_prop_lookup_flags".}
else:
  static :
    hint("Declaration of " & "internal_lv_style_prop_lookup_flags" &
        " already exists, not redeclaring")
when not declared(lv_style_set_width):
  proc lv_style_set_width*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_min_width):
  proc lv_style_set_min_width*(style: ptr lv_style_t_570426579;
                               value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_min_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_min_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_max_width):
  proc lv_style_set_max_width*(style: ptr lv_style_t_570426579;
                               value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_max_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_max_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_height):
  proc lv_style_set_height*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_height".}
else:
  static :
    hint("Declaration of " & "lv_style_set_height" &
        " already exists, not redeclaring")
when not declared(lv_style_set_min_height):
  proc lv_style_set_min_height*(style: ptr lv_style_t_570426579;
                                value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_min_height".}
else:
  static :
    hint("Declaration of " & "lv_style_set_min_height" &
        " already exists, not redeclaring")
when not declared(lv_style_set_max_height):
  proc lv_style_set_max_height*(style: ptr lv_style_t_570426579;
                                value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_max_height".}
else:
  static :
    hint("Declaration of " & "lv_style_set_max_height" &
        " already exists, not redeclaring")
when not declared(lv_style_set_x):
  proc lv_style_set_x*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_x".}
else:
  static :
    hint("Declaration of " & "lv_style_set_x" &
        " already exists, not redeclaring")
when not declared(lv_style_set_y):
  proc lv_style_set_y*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_y".}
else:
  static :
    hint("Declaration of " & "lv_style_set_y" &
        " already exists, not redeclaring")
when not declared(lv_style_set_align):
  proc lv_style_set_align*(style: ptr lv_style_t_570426579; value: lv_align_t_570426477): void {.
      cdecl, importc: "lv_style_set_align".}
else:
  static :
    hint("Declaration of " & "lv_style_set_align" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transform_width):
  proc lv_style_set_transform_width*(style: ptr lv_style_t_570426579;
                                     value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_transform_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transform_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transform_height):
  proc lv_style_set_transform_height*(style: ptr lv_style_t_570426579;
                                      value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_transform_height".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transform_height" &
        " already exists, not redeclaring")
when not declared(lv_style_set_translate_x):
  proc lv_style_set_translate_x*(style: ptr lv_style_t_570426579;
                                 value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_translate_x".}
else:
  static :
    hint("Declaration of " & "lv_style_set_translate_x" &
        " already exists, not redeclaring")
when not declared(lv_style_set_translate_y):
  proc lv_style_set_translate_y*(style: ptr lv_style_t_570426579;
                                 value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_translate_y".}
else:
  static :
    hint("Declaration of " & "lv_style_set_translate_y" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transform_zoom):
  proc lv_style_set_transform_zoom*(style: ptr lv_style_t_570426579;
                                    value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_transform_zoom".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transform_zoom" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transform_angle):
  proc lv_style_set_transform_angle*(style: ptr lv_style_t_570426579;
                                     value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_transform_angle".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transform_angle" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transform_pivot_x):
  proc lv_style_set_transform_pivot_x*(style: ptr lv_style_t_570426579;
                                       value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_transform_pivot_x".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transform_pivot_x" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transform_pivot_y):
  proc lv_style_set_transform_pivot_y*(style: ptr lv_style_t_570426579;
                                       value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_transform_pivot_y".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transform_pivot_y" &
        " already exists, not redeclaring")
when not declared(lv_style_set_pad_top):
  proc lv_style_set_pad_top*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_pad_top".}
else:
  static :
    hint("Declaration of " & "lv_style_set_pad_top" &
        " already exists, not redeclaring")
when not declared(lv_style_set_pad_bottom):
  proc lv_style_set_pad_bottom*(style: ptr lv_style_t_570426579;
                                value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_pad_bottom".}
else:
  static :
    hint("Declaration of " & "lv_style_set_pad_bottom" &
        " already exists, not redeclaring")
when not declared(lv_style_set_pad_left):
  proc lv_style_set_pad_left*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_pad_left".}
else:
  static :
    hint("Declaration of " & "lv_style_set_pad_left" &
        " already exists, not redeclaring")
when not declared(lv_style_set_pad_right):
  proc lv_style_set_pad_right*(style: ptr lv_style_t_570426579;
                               value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_pad_right".}
else:
  static :
    hint("Declaration of " & "lv_style_set_pad_right" &
        " already exists, not redeclaring")
when not declared(lv_style_set_pad_row):
  proc lv_style_set_pad_row*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_pad_row".}
else:
  static :
    hint("Declaration of " & "lv_style_set_pad_row" &
        " already exists, not redeclaring")
when not declared(lv_style_set_pad_column):
  proc lv_style_set_pad_column*(style: ptr lv_style_t_570426579;
                                value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_pad_column".}
else:
  static :
    hint("Declaration of " & "lv_style_set_pad_column" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_color):
  proc lv_style_set_bg_color*(style: ptr lv_style_t_570426579; value: lv_color_t_570426405): void {.
      cdecl, importc: "lv_style_set_bg_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_opa):
  proc lv_style_set_bg_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_bg_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_grad_color):
  proc lv_style_set_bg_grad_color*(style: ptr lv_style_t_570426579;
                                   value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_bg_grad_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_grad_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_grad_dir):
  proc lv_style_set_bg_grad_dir*(style: ptr lv_style_t_570426579;
                                 value: lv_grad_dir_t_570426547): void {.cdecl,
      importc: "lv_style_set_bg_grad_dir".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_grad_dir" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_main_stop):
  proc lv_style_set_bg_main_stop*(style: ptr lv_style_t_570426579;
                                  value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_bg_main_stop".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_main_stop" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_grad_stop):
  proc lv_style_set_bg_grad_stop*(style: ptr lv_style_t_570426579;
                                  value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_bg_grad_stop".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_grad_stop" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_grad):
  proc lv_style_set_bg_grad*(style: ptr lv_style_t_570426579;
                             value: ptr lv_grad_dsc_t_570426557): void {.cdecl,
      importc: "lv_style_set_bg_grad".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_grad" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_dither_mode):
  proc lv_style_set_bg_dither_mode*(style: ptr lv_style_t_570426579;
                                    value: lv_dither_mode_t_570426549): void {.
      cdecl, importc: "lv_style_set_bg_dither_mode".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_dither_mode" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_img_src):
  proc lv_style_set_bg_img_src*(style: ptr lv_style_t_570426579; value: pointer): void {.
      cdecl, importc: "lv_style_set_bg_img_src".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_img_src" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_img_opa):
  proc lv_style_set_bg_img_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_bg_img_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_img_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_img_recolor):
  proc lv_style_set_bg_img_recolor*(style: ptr lv_style_t_570426579;
                                    value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_bg_img_recolor".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_img_recolor" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_img_recolor_opa):
  proc lv_style_set_bg_img_recolor_opa*(style: ptr lv_style_t_570426579;
                                        value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_bg_img_recolor_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_img_recolor_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_bg_img_tiled):
  proc lv_style_set_bg_img_tiled*(style: ptr lv_style_t_570426579; value: bool): void {.
      cdecl, importc: "lv_style_set_bg_img_tiled".}
else:
  static :
    hint("Declaration of " & "lv_style_set_bg_img_tiled" &
        " already exists, not redeclaring")
when not declared(lv_style_set_border_color):
  proc lv_style_set_border_color*(style: ptr lv_style_t_570426579;
                                  value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_border_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_border_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_border_opa):
  proc lv_style_set_border_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_border_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_border_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_border_width):
  proc lv_style_set_border_width*(style: ptr lv_style_t_570426579;
                                  value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_border_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_border_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_border_side):
  proc lv_style_set_border_side*(style: ptr lv_style_t_570426579;
                                 value: lv_border_side_t_570426545): void {.
      cdecl, importc: "lv_style_set_border_side".}
else:
  static :
    hint("Declaration of " & "lv_style_set_border_side" &
        " already exists, not redeclaring")
when not declared(lv_style_set_border_post):
  proc lv_style_set_border_post*(style: ptr lv_style_t_570426579; value: bool): void {.
      cdecl, importc: "lv_style_set_border_post".}
else:
  static :
    hint("Declaration of " & "lv_style_set_border_post" &
        " already exists, not redeclaring")
when not declared(lv_style_set_outline_width):
  proc lv_style_set_outline_width*(style: ptr lv_style_t_570426579;
                                   value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_outline_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_outline_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_outline_color):
  proc lv_style_set_outline_color*(style: ptr lv_style_t_570426579;
                                   value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_outline_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_outline_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_outline_opa):
  proc lv_style_set_outline_opa*(style: ptr lv_style_t_570426579;
                                 value: lv_opa_t_570426521): void {.cdecl,
      importc: "lv_style_set_outline_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_outline_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_outline_pad):
  proc lv_style_set_outline_pad*(style: ptr lv_style_t_570426579;
                                 value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_outline_pad".}
else:
  static :
    hint("Declaration of " & "lv_style_set_outline_pad" &
        " already exists, not redeclaring")
when not declared(lv_style_set_shadow_width):
  proc lv_style_set_shadow_width*(style: ptr lv_style_t_570426579;
                                  value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_shadow_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_shadow_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_shadow_ofs_x):
  proc lv_style_set_shadow_ofs_x*(style: ptr lv_style_t_570426579;
                                  value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_shadow_ofs_x".}
else:
  static :
    hint("Declaration of " & "lv_style_set_shadow_ofs_x" &
        " already exists, not redeclaring")
when not declared(lv_style_set_shadow_ofs_y):
  proc lv_style_set_shadow_ofs_y*(style: ptr lv_style_t_570426579;
                                  value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_shadow_ofs_y".}
else:
  static :
    hint("Declaration of " & "lv_style_set_shadow_ofs_y" &
        " already exists, not redeclaring")
when not declared(lv_style_set_shadow_spread):
  proc lv_style_set_shadow_spread*(style: ptr lv_style_t_570426579;
                                   value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_shadow_spread".}
else:
  static :
    hint("Declaration of " & "lv_style_set_shadow_spread" &
        " already exists, not redeclaring")
when not declared(lv_style_set_shadow_color):
  proc lv_style_set_shadow_color*(style: ptr lv_style_t_570426579;
                                  value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_shadow_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_shadow_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_shadow_opa):
  proc lv_style_set_shadow_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_shadow_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_shadow_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_img_opa):
  proc lv_style_set_img_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_img_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_img_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_img_recolor):
  proc lv_style_set_img_recolor*(style: ptr lv_style_t_570426579;
                                 value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_img_recolor".}
else:
  static :
    hint("Declaration of " & "lv_style_set_img_recolor" &
        " already exists, not redeclaring")
when not declared(lv_style_set_img_recolor_opa):
  proc lv_style_set_img_recolor_opa*(style: ptr lv_style_t_570426579;
                                     value: lv_opa_t_570426521): void {.cdecl,
      importc: "lv_style_set_img_recolor_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_img_recolor_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_line_width):
  proc lv_style_set_line_width*(style: ptr lv_style_t_570426579;
                                value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_line_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_line_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_line_dash_width):
  proc lv_style_set_line_dash_width*(style: ptr lv_style_t_570426579;
                                     value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_line_dash_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_line_dash_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_line_dash_gap):
  proc lv_style_set_line_dash_gap*(style: ptr lv_style_t_570426579;
                                   value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_line_dash_gap".}
else:
  static :
    hint("Declaration of " & "lv_style_set_line_dash_gap" &
        " already exists, not redeclaring")
when not declared(lv_style_set_line_rounded):
  proc lv_style_set_line_rounded*(style: ptr lv_style_t_570426579; value: bool): void {.
      cdecl, importc: "lv_style_set_line_rounded".}
else:
  static :
    hint("Declaration of " & "lv_style_set_line_rounded" &
        " already exists, not redeclaring")
when not declared(lv_style_set_line_color):
  proc lv_style_set_line_color*(style: ptr lv_style_t_570426579;
                                value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_line_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_line_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_line_opa):
  proc lv_style_set_line_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_line_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_line_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_arc_width):
  proc lv_style_set_arc_width*(style: ptr lv_style_t_570426579;
                               value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_arc_width".}
else:
  static :
    hint("Declaration of " & "lv_style_set_arc_width" &
        " already exists, not redeclaring")
when not declared(lv_style_set_arc_rounded):
  proc lv_style_set_arc_rounded*(style: ptr lv_style_t_570426579; value: bool): void {.
      cdecl, importc: "lv_style_set_arc_rounded".}
else:
  static :
    hint("Declaration of " & "lv_style_set_arc_rounded" &
        " already exists, not redeclaring")
when not declared(lv_style_set_arc_color):
  proc lv_style_set_arc_color*(style: ptr lv_style_t_570426579;
                               value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_arc_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_arc_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_arc_opa):
  proc lv_style_set_arc_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_arc_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_arc_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_arc_img_src):
  proc lv_style_set_arc_img_src*(style: ptr lv_style_t_570426579; value: pointer): void {.
      cdecl, importc: "lv_style_set_arc_img_src".}
else:
  static :
    hint("Declaration of " & "lv_style_set_arc_img_src" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_color):
  proc lv_style_set_text_color*(style: ptr lv_style_t_570426579;
                                value: lv_color_t_570426405): void {.cdecl,
      importc: "lv_style_set_text_color".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_color" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_opa):
  proc lv_style_set_text_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_text_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_font):
  proc lv_style_set_text_font*(style: ptr lv_style_t_570426579;
                               value: ptr lv_font_t_570426497): void {.cdecl,
      importc: "lv_style_set_text_font".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_font" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_letter_space):
  proc lv_style_set_text_letter_space*(style: ptr lv_style_t_570426579;
                                       value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_text_letter_space".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_letter_space" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_line_space):
  proc lv_style_set_text_line_space*(style: ptr lv_style_t_570426579;
                                     value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_text_line_space".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_line_space" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_decor):
  proc lv_style_set_text_decor*(style: ptr lv_style_t_570426579;
                                value: lv_text_decor_t_570426543): void {.cdecl,
      importc: "lv_style_set_text_decor".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_decor" &
        " already exists, not redeclaring")
when not declared(lv_style_set_text_align):
  proc lv_style_set_text_align*(style: ptr lv_style_t_570426579;
                                value: lv_text_align_t_570426537): void {.cdecl,
      importc: "lv_style_set_text_align".}
else:
  static :
    hint("Declaration of " & "lv_style_set_text_align" &
        " already exists, not redeclaring")
when not declared(lv_style_set_radius):
  proc lv_style_set_radius*(style: ptr lv_style_t_570426579; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_radius".}
else:
  static :
    hint("Declaration of " & "lv_style_set_radius" &
        " already exists, not redeclaring")
when not declared(lv_style_set_clip_corner):
  proc lv_style_set_clip_corner*(style: ptr lv_style_t_570426579; value: bool): void {.
      cdecl, importc: "lv_style_set_clip_corner".}
else:
  static :
    hint("Declaration of " & "lv_style_set_clip_corner" &
        " already exists, not redeclaring")
when not declared(lv_style_set_opa):
  proc lv_style_set_opa*(style: ptr lv_style_t_570426579; value: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_style_set_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_opa_layered):
  proc lv_style_set_opa_layered*(style: ptr lv_style_t_570426579;
                                 value: lv_opa_t_570426521): void {.cdecl,
      importc: "lv_style_set_opa_layered".}
else:
  static :
    hint("Declaration of " & "lv_style_set_opa_layered" &
        " already exists, not redeclaring")
when not declared(lv_style_set_color_filter_dsc):
  proc lv_style_set_color_filter_dsc*(style: ptr lv_style_t_570426579;
                                      value: ptr lv_color_filter_dsc_t_570426527): void {.
      cdecl, importc: "lv_style_set_color_filter_dsc".}
else:
  static :
    hint("Declaration of " & "lv_style_set_color_filter_dsc" &
        " already exists, not redeclaring")
when not declared(lv_style_set_color_filter_opa):
  proc lv_style_set_color_filter_opa*(style: ptr lv_style_t_570426579;
                                      value: lv_opa_t_570426521): void {.cdecl,
      importc: "lv_style_set_color_filter_opa".}
else:
  static :
    hint("Declaration of " & "lv_style_set_color_filter_opa" &
        " already exists, not redeclaring")
when not declared(lv_style_set_anim):
  proc lv_style_set_anim*(style: ptr lv_style_t_570426579; value: ptr lv_anim_t_570426457): void {.
      cdecl, importc: "lv_style_set_anim".}
else:
  static :
    hint("Declaration of " & "lv_style_set_anim" &
        " already exists, not redeclaring")
when not declared(lv_style_set_anim_time):
  proc lv_style_set_anim_time*(style: ptr lv_style_t_570426579; value: uint32): void {.
      cdecl, importc: "lv_style_set_anim_time".}
else:
  static :
    hint("Declaration of " & "lv_style_set_anim_time" &
        " already exists, not redeclaring")
when not declared(lv_style_set_anim_speed):
  proc lv_style_set_anim_speed*(style: ptr lv_style_t_570426579; value: uint32): void {.
      cdecl, importc: "lv_style_set_anim_speed".}
else:
  static :
    hint("Declaration of " & "lv_style_set_anim_speed" &
        " already exists, not redeclaring")
when not declared(lv_style_set_transition):
  proc lv_style_set_transition*(style: ptr lv_style_t_570426579;
                                value: ptr lv_style_transition_dsc_t_570426571): void {.
      cdecl, importc: "lv_style_set_transition".}
else:
  static :
    hint("Declaration of " & "lv_style_set_transition" &
        " already exists, not redeclaring")
when not declared(lv_style_set_blend_mode):
  proc lv_style_set_blend_mode*(style: ptr lv_style_t_570426579;
                                value: lv_blend_mode_t_570426541): void {.cdecl,
      importc: "lv_style_set_blend_mode".}
else:
  static :
    hint("Declaration of " & "lv_style_set_blend_mode" &
        " already exists, not redeclaring")
when not declared(lv_style_set_layout):
  proc lv_style_set_layout*(style: ptr lv_style_t_570426579; value: uint16): void {.
      cdecl, importc: "lv_style_set_layout".}
else:
  static :
    hint("Declaration of " & "lv_style_set_layout" &
        " already exists, not redeclaring")
when not declared(lv_style_set_base_dir):
  proc lv_style_set_base_dir*(style: ptr lv_style_t_570426579;
                              value: lv_base_dir_t_570426539): void {.cdecl,
      importc: "lv_style_set_base_dir".}
else:
  static :
    hint("Declaration of " & "lv_style_set_base_dir" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_alloc):
  proc lv_img_buf_alloc*(w: lv_coord_t_570426467; h: lv_coord_t_570426467;
                         cf: lv_img_cf_t_570426581): ptr lv_img_dsc_t_570426589 {.
      cdecl, importc: "lv_img_buf_alloc".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_alloc" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_get_px_color):
  proc lv_img_buf_get_px_color*(dsc: ptr lv_img_dsc_t_570426589; x: lv_coord_t_570426467;
                                y: lv_coord_t_570426467; color: lv_color_t_570426405): lv_color_t_570426405 {.
      cdecl, importc: "lv_img_buf_get_px_color".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_get_px_color" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_get_px_alpha):
  proc lv_img_buf_get_px_alpha*(dsc: ptr lv_img_dsc_t_570426589; x: lv_coord_t_570426467;
                                y: lv_coord_t_570426467): lv_opa_t_570426521 {.
      cdecl, importc: "lv_img_buf_get_px_alpha".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_get_px_alpha" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_set_px_color):
  proc lv_img_buf_set_px_color*(dsc: ptr lv_img_dsc_t_570426589; x: lv_coord_t_570426467;
                                y: lv_coord_t_570426467; c: lv_color_t_570426405): void {.
      cdecl, importc: "lv_img_buf_set_px_color".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_set_px_color" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_set_px_alpha):
  proc lv_img_buf_set_px_alpha*(dsc: ptr lv_img_dsc_t_570426589; x: lv_coord_t_570426467;
                                y: lv_coord_t_570426467; opa: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_img_buf_set_px_alpha".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_set_px_alpha" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_set_palette):
  proc lv_img_buf_set_palette*(dsc: ptr lv_img_dsc_t_570426589; id: uint8;
                               c: lv_color_t_570426405): void {.cdecl,
      importc: "lv_img_buf_set_palette".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_set_palette" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_free):
  proc lv_img_buf_free*(dsc: ptr lv_img_dsc_t_570426589): void {.cdecl,
      importc: "lv_img_buf_free".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_free" &
        " already exists, not redeclaring")
when not declared(lv_img_buf_get_img_size):
  proc lv_img_buf_get_img_size*(w: lv_coord_t_570426467; h: lv_coord_t_570426467;
                                cf: lv_img_cf_t_570426581): uint32 {.cdecl,
      importc: "lv_img_buf_get_img_size".}
else:
  static :
    hint("Declaration of " & "lv_img_buf_get_img_size" &
        " already exists, not redeclaring")
when not declared(internal_lv_img_buf_get_transformed_area):
  proc internal_lv_img_buf_get_transformed_area*(res: ptr lv_area_t_570426475;
      w: lv_coord_t_570426467; h: lv_coord_t_570426467; angle: int16;
      zoom: uint16; pivot: ptr lv_point_t_570426471): void {.cdecl,
      importc: "_lv_img_buf_get_transformed_area".}
else:
  static :
    hint("Declaration of " & "internal_lv_img_buf_get_transformed_area" &
        " already exists, not redeclaring")
when not declared(internal_lv_fs_init):
  proc internal_lv_fs_init*(): void {.cdecl, importc: "_lv_fs_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_fs_init" &
        " already exists, not redeclaring")
when not declared(lv_fs_drv_init):
  proc lv_fs_drv_init*(drv: ptr lv_fs_drv_t_570426601): void {.cdecl,
      importc: "lv_fs_drv_init".}
else:
  static :
    hint("Declaration of " & "lv_fs_drv_init" &
        " already exists, not redeclaring")
when not declared(lv_fs_drv_register):
  proc lv_fs_drv_register*(drv: ptr lv_fs_drv_t_570426601): void {.cdecl,
      importc: "lv_fs_drv_register".}
else:
  static :
    hint("Declaration of " & "lv_fs_drv_register" &
        " already exists, not redeclaring")
when not declared(lv_fs_get_drv):
  proc lv_fs_get_drv*(letter: cschar): ptr lv_fs_drv_t_570426601 {.cdecl,
      importc: "lv_fs_get_drv".}
else:
  static :
    hint("Declaration of " & "lv_fs_get_drv" &
        " already exists, not redeclaring")
when not declared(lv_fs_is_ready):
  proc lv_fs_is_ready*(letter: cschar): bool {.cdecl, importc: "lv_fs_is_ready".}
else:
  static :
    hint("Declaration of " & "lv_fs_is_ready" &
        " already exists, not redeclaring")
when not declared(lv_fs_open):
  proc lv_fs_open*(file_p: ptr lv_fs_file_t_570426609; path: cstring;
                   mode: lv_fs_mode_t_570426593): lv_fs_res_t_570426591 {.cdecl,
      importc: "lv_fs_open".}
else:
  static :
    hint("Declaration of " & "lv_fs_open" & " already exists, not redeclaring")
when not declared(lv_fs_close):
  proc lv_fs_close*(file_p: ptr lv_fs_file_t_570426609): lv_fs_res_t_570426591 {.
      cdecl, importc: "lv_fs_close".}
else:
  static :
    hint("Declaration of " & "lv_fs_close" & " already exists, not redeclaring")
when not declared(lv_fs_read):
  proc lv_fs_read*(file_p: ptr lv_fs_file_t_570426609; buf: pointer;
                   btr: uint32; br: ptr uint32): lv_fs_res_t_570426591 {.cdecl,
      importc: "lv_fs_read".}
else:
  static :
    hint("Declaration of " & "lv_fs_read" & " already exists, not redeclaring")
when not declared(lv_fs_write):
  proc lv_fs_write*(file_p: ptr lv_fs_file_t_570426609; buf: pointer;
                    btw: uint32; bw: ptr uint32): lv_fs_res_t_570426591 {.cdecl,
      importc: "lv_fs_write".}
else:
  static :
    hint("Declaration of " & "lv_fs_write" & " already exists, not redeclaring")
when not declared(lv_fs_seek):
  proc lv_fs_seek*(file_p: ptr lv_fs_file_t_570426609; pos: uint32;
                   whence: lv_fs_whence_t_570426597): lv_fs_res_t_570426591 {.
      cdecl, importc: "lv_fs_seek".}
else:
  static :
    hint("Declaration of " & "lv_fs_seek" & " already exists, not redeclaring")
when not declared(lv_fs_tell):
  proc lv_fs_tell*(file_p: ptr lv_fs_file_t_570426609; pos: ptr uint32): lv_fs_res_t_570426591 {.
      cdecl, importc: "lv_fs_tell".}
else:
  static :
    hint("Declaration of " & "lv_fs_tell" & " already exists, not redeclaring")
when not declared(lv_fs_dir_open):
  proc lv_fs_dir_open*(rddir_p: ptr lv_fs_dir_t_570426613; path: cstring): lv_fs_res_t_570426591 {.
      cdecl, importc: "lv_fs_dir_open".}
else:
  static :
    hint("Declaration of " & "lv_fs_dir_open" &
        " already exists, not redeclaring")
when not declared(lv_fs_dir_read):
  proc lv_fs_dir_read*(rddir_p: ptr lv_fs_dir_t_570426613; fn: cstring): lv_fs_res_t_570426591 {.
      cdecl, importc: "lv_fs_dir_read".}
else:
  static :
    hint("Declaration of " & "lv_fs_dir_read" &
        " already exists, not redeclaring")
when not declared(lv_fs_dir_close):
  proc lv_fs_dir_close*(rddir_p: ptr lv_fs_dir_t_570426613): lv_fs_res_t_570426591 {.
      cdecl, importc: "lv_fs_dir_close".}
else:
  static :
    hint("Declaration of " & "lv_fs_dir_close" &
        " already exists, not redeclaring")
when not declared(lv_fs_get_letters):
  proc lv_fs_get_letters*(buf: cstring): cstring {.cdecl,
      importc: "lv_fs_get_letters".}
else:
  static :
    hint("Declaration of " & "lv_fs_get_letters" &
        " already exists, not redeclaring")
when not declared(lv_fs_get_ext):
  proc lv_fs_get_ext*(fn: cstring): cstring {.cdecl, importc: "lv_fs_get_ext".}
else:
  static :
    hint("Declaration of " & "lv_fs_get_ext" &
        " already exists, not redeclaring")
when not declared(lv_fs_up):
  proc lv_fs_up*(path: cstring): cstring {.cdecl, importc: "lv_fs_up".}
else:
  static :
    hint("Declaration of " & "lv_fs_up" & " already exists, not redeclaring")
when not declared(lv_fs_get_last):
  proc lv_fs_get_last*(path: cstring): cstring {.cdecl,
      importc: "lv_fs_get_last".}
else:
  static :
    hint("Declaration of " & "lv_fs_get_last" &
        " already exists, not redeclaring")
when not declared(internal_lv_img_decoder_init):
  proc internal_lv_img_decoder_init*(): void {.cdecl,
      importc: "_lv_img_decoder_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_img_decoder_init" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_get_info):
  proc lv_img_decoder_get_info*(src: pointer; header: ptr lv_img_header_t_570426585): lv_res_t_570426407 {.
      cdecl, importc: "lv_img_decoder_get_info".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_get_info" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_open):
  proc lv_img_decoder_open*(dsc: ptr lv_img_decoder_dsc_t_570426631;
                            src: pointer; color: lv_color_t_570426405;
                            frame_id: int32): lv_res_t_570426407 {.cdecl,
      importc: "lv_img_decoder_open".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_open" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_read_line):
  proc lv_img_decoder_read_line*(dsc: ptr lv_img_decoder_dsc_t_570426631;
                                 x: lv_coord_t_570426467; y: lv_coord_t_570426467;
                                 len: lv_coord_t_570426467; buf: ptr uint8): lv_res_t_570426407 {.
      cdecl, importc: "lv_img_decoder_read_line".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_read_line" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_close):
  proc lv_img_decoder_close*(dsc: ptr lv_img_decoder_dsc_t_570426631): void {.
      cdecl, importc: "lv_img_decoder_close".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_close" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_create):
  proc lv_img_decoder_create*(): ptr lv_img_decoder_t_570426629 {.cdecl,
      importc: "lv_img_decoder_create".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_create" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_delete):
  proc lv_img_decoder_delete*(decoder: ptr lv_img_decoder_t_570426629): void {.
      cdecl, importc: "lv_img_decoder_delete".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_delete" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_set_info_cb):
  proc lv_img_decoder_set_info_cb*(decoder: ptr lv_img_decoder_t_570426629;
                                   info_cb: lv_img_decoder_info_f_t_570426617): void {.
      cdecl, importc: "lv_img_decoder_set_info_cb".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_set_info_cb" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_set_open_cb):
  proc lv_img_decoder_set_open_cb*(decoder: ptr lv_img_decoder_t_570426629;
                                   open_cb: lv_img_decoder_open_f_t_570426621): void {.
      cdecl, importc: "lv_img_decoder_set_open_cb".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_set_open_cb" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_set_read_line_cb):
  proc lv_img_decoder_set_read_line_cb*(decoder: ptr lv_img_decoder_t_570426629;
      read_line_cb: lv_img_decoder_read_line_f_t_570426625): void {.cdecl,
      importc: "lv_img_decoder_set_read_line_cb".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_set_read_line_cb" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_set_close_cb):
  proc lv_img_decoder_set_close_cb*(decoder: ptr lv_img_decoder_t_570426629;
                                    close_cb: lv_img_decoder_close_f_t_570426627): void {.
      cdecl, importc: "lv_img_decoder_set_close_cb".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_set_close_cb" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_built_in_info):
  proc lv_img_decoder_built_in_info*(decoder: ptr lv_img_decoder_t_570426629;
                                     src: pointer; header: ptr lv_img_header_t_570426585): lv_res_t_570426407 {.
      cdecl, importc: "lv_img_decoder_built_in_info".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_built_in_info" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_built_in_open):
  proc lv_img_decoder_built_in_open*(decoder: ptr lv_img_decoder_t_570426629;
                                     dsc: ptr lv_img_decoder_dsc_t_570426631): lv_res_t_570426407 {.
      cdecl, importc: "lv_img_decoder_built_in_open".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_built_in_open" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_built_in_read_line):
  proc lv_img_decoder_built_in_read_line*(decoder: ptr lv_img_decoder_t_570426629;
      dsc: ptr lv_img_decoder_dsc_t_570426631; x: lv_coord_t_570426467;
      y: lv_coord_t_570426467; len: lv_coord_t_570426467; buf: ptr uint8): lv_res_t_570426407 {.
      cdecl, importc: "lv_img_decoder_built_in_read_line".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_built_in_read_line" &
        " already exists, not redeclaring")
when not declared(lv_img_decoder_built_in_close):
  proc lv_img_decoder_built_in_close*(decoder: ptr lv_img_decoder_t_570426629;
                                      dsc: ptr lv_img_decoder_dsc_t_570426631): void {.
      cdecl, importc: "lv_img_decoder_built_in_close".}
else:
  static :
    hint("Declaration of " & "lv_img_decoder_built_in_close" &
        " already exists, not redeclaring")
when not declared(internal_lv_img_cache_open):
  proc internal_lv_img_cache_open*(src: pointer; color: lv_color_t_570426405;
                                   frame_id: int32): ptr internal_lv_img_cache_entry_t_570426635 {.
      cdecl, importc: "_lv_img_cache_open".}
else:
  static :
    hint("Declaration of " & "internal_lv_img_cache_open" &
        " already exists, not redeclaring")
when not declared(lv_img_cache_set_size):
  proc lv_img_cache_set_size*(new_slot_num: uint16): void {.cdecl,
      importc: "lv_img_cache_set_size".}
else:
  static :
    hint("Declaration of " & "lv_img_cache_set_size" &
        " already exists, not redeclaring")
when not declared(lv_img_cache_invalidate_src):
  proc lv_img_cache_invalidate_src*(src: pointer): void {.cdecl,
      importc: "lv_img_cache_invalidate_src".}
else:
  static :
    hint("Declaration of " & "lv_img_cache_invalidate_src" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_pos):
  proc lv_obj_set_pos*(obj: ptr struct_lv_obj_t_570426639; x: lv_coord_t_570426467;
                       y: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_obj_set_pos".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_pos" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_x):
  proc lv_obj_set_x*(obj: ptr struct_lv_obj_t_570426639; x: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_obj_set_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_x" & " already exists, not redeclaring")
when not declared(lv_obj_set_y):
  proc lv_obj_set_y*(obj: ptr struct_lv_obj_t_570426639; y: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_obj_set_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_y" & " already exists, not redeclaring")
when not declared(lv_obj_set_size):
  proc lv_obj_set_size*(obj: ptr struct_lv_obj_t_570426639; w: lv_coord_t_570426467;
                        h: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_obj_set_size".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_size" &
        " already exists, not redeclaring")
when not declared(lv_obj_refr_size):
  proc lv_obj_refr_size*(obj: ptr struct_lv_obj_t_570426639): bool {.cdecl,
      importc: "lv_obj_refr_size".}
else:
  static :
    hint("Declaration of " & "lv_obj_refr_size" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_width):
  proc lv_obj_set_width*(obj: ptr struct_lv_obj_t_570426639; w: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_obj_set_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_height):
  proc lv_obj_set_height*(obj: ptr struct_lv_obj_t_570426639; h: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_obj_set_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_content_width):
  proc lv_obj_set_content_width*(obj: ptr struct_lv_obj_t_570426639;
                                 w: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_obj_set_content_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_content_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_content_height):
  proc lv_obj_set_content_height*(obj: ptr struct_lv_obj_t_570426639;
                                  h: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_obj_set_content_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_content_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_layout):
  proc lv_obj_set_layout*(obj: ptr struct_lv_obj_t_570426639; layout: uint32): void {.
      cdecl, importc: "lv_obj_set_layout".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_layout" &
        " already exists, not redeclaring")
when not declared(lv_obj_is_layout_positioned):
  proc lv_obj_is_layout_positioned*(obj: ptr struct_lv_obj_t_570426639): bool {.
      cdecl, importc: "lv_obj_is_layout_positioned".}
else:
  static :
    hint("Declaration of " & "lv_obj_is_layout_positioned" &
        " already exists, not redeclaring")
when not declared(lv_obj_mark_layout_as_dirty):
  proc lv_obj_mark_layout_as_dirty*(obj: ptr struct_lv_obj_t_570426639): void {.
      cdecl, importc: "lv_obj_mark_layout_as_dirty".}
else:
  static :
    hint("Declaration of " & "lv_obj_mark_layout_as_dirty" &
        " already exists, not redeclaring")
when not declared(lv_obj_update_layout):
  proc lv_obj_update_layout*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_update_layout".}
else:
  static :
    hint("Declaration of " & "lv_obj_update_layout" &
        " already exists, not redeclaring")
when not declared(lv_layout_register):
  proc lv_layout_register*(cb: lv_layout_update_cb_t_570426637;
                           user_data: pointer): uint32 {.cdecl,
      importc: "lv_layout_register".}
else:
  static :
    hint("Declaration of " & "lv_layout_register" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_align):
  proc lv_obj_set_align*(obj: ptr struct_lv_obj_t_570426639; align: lv_align_t_570426477): void {.
      cdecl, importc: "lv_obj_set_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_align):
  proc lv_obj_align*(obj: ptr struct_lv_obj_t_570426639; align: lv_align_t_570426477;
                     x_ofs: lv_coord_t_570426467; y_ofs: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_obj_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_align" & " already exists, not redeclaring")
when not declared(lv_obj_align_to):
  proc lv_obj_align_to*(obj: ptr struct_lv_obj_t_570426639;
                        base: ptr struct_lv_obj_t_570426639; align: lv_align_t_570426477;
                        x_ofs: lv_coord_t_570426467; y_ofs: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_obj_align_to".}
else:
  static :
    hint("Declaration of " & "lv_obj_align_to" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_coords):
  proc lv_obj_get_coords*(obj: ptr struct_lv_obj_t_570426639;
                          coords: ptr lv_area_t_570426475): void {.cdecl,
      importc: "lv_obj_get_coords".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_coords" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_x):
  proc lv_obj_get_x*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_x" & " already exists, not redeclaring")
when not declared(lv_obj_get_x2):
  proc lv_obj_get_x2*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_x2".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_x2" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_y):
  proc lv_obj_get_y*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_y" & " already exists, not redeclaring")
when not declared(lv_obj_get_y2):
  proc lv_obj_get_y2*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_y2".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_y2" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_x_aligned):
  proc lv_obj_get_x_aligned*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_x_aligned".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_x_aligned" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_y_aligned):
  proc lv_obj_get_y_aligned*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_y_aligned".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_y_aligned" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_width):
  proc lv_obj_get_width*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_height):
  proc lv_obj_get_height*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_content_width):
  proc lv_obj_get_content_width*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_content_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_content_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_content_height):
  proc lv_obj_get_content_height*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_content_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_content_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_content_coords):
  proc lv_obj_get_content_coords*(obj: ptr struct_lv_obj_t_570426639;
                                  area: ptr lv_area_t_570426475): void {.cdecl,
      importc: "lv_obj_get_content_coords".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_content_coords" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_self_width):
  proc lv_obj_get_self_width*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_self_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_self_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_self_height):
  proc lv_obj_get_self_height*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_self_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_self_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_refresh_self_size):
  proc lv_obj_refresh_self_size*(obj: ptr struct_lv_obj_t_570426639): bool {.
      cdecl, importc: "lv_obj_refresh_self_size".}
else:
  static :
    hint("Declaration of " & "lv_obj_refresh_self_size" &
        " already exists, not redeclaring")
when not declared(lv_obj_refr_pos):
  proc lv_obj_refr_pos*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_refr_pos".}
else:
  static :
    hint("Declaration of " & "lv_obj_refr_pos" &
        " already exists, not redeclaring")
when not declared(lv_obj_move_to):
  proc lv_obj_move_to*(obj: ptr struct_lv_obj_t_570426639; x: lv_coord_t_570426467;
                       y: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_obj_move_to".}
else:
  static :
    hint("Declaration of " & "lv_obj_move_to" &
        " already exists, not redeclaring")
when not declared(lv_obj_move_children_by):
  proc lv_obj_move_children_by*(obj: ptr struct_lv_obj_t_570426639;
                                x_diff: lv_coord_t_570426467;
                                y_diff: lv_coord_t_570426467;
                                ignore_floating: bool): void {.cdecl,
      importc: "lv_obj_move_children_by".}
else:
  static :
    hint("Declaration of " & "lv_obj_move_children_by" &
        " already exists, not redeclaring")
when not declared(lv_obj_transform_point):
  proc lv_obj_transform_point*(obj: ptr struct_lv_obj_t_570426639;
                               p: ptr lv_point_t_570426471; recursive: bool;
                               inv: bool): void {.cdecl,
      importc: "lv_obj_transform_point".}
else:
  static :
    hint("Declaration of " & "lv_obj_transform_point" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_transformed_area):
  proc lv_obj_get_transformed_area*(obj: ptr struct_lv_obj_t_570426639;
                                    area: ptr lv_area_t_570426475;
                                    recursive: bool; inv: bool): void {.cdecl,
      importc: "lv_obj_get_transformed_area".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_transformed_area" &
        " already exists, not redeclaring")
when not declared(lv_obj_invalidate_area):
  proc lv_obj_invalidate_area*(obj: ptr struct_lv_obj_t_570426639;
                               area: ptr lv_area_t_570426475): void {.cdecl,
      importc: "lv_obj_invalidate_area".}
else:
  static :
    hint("Declaration of " & "lv_obj_invalidate_area" &
        " already exists, not redeclaring")
when not declared(lv_obj_invalidate):
  proc lv_obj_invalidate*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_invalidate".}
else:
  static :
    hint("Declaration of " & "lv_obj_invalidate" &
        " already exists, not redeclaring")
when not declared(lv_obj_area_is_visible):
  proc lv_obj_area_is_visible*(obj: ptr struct_lv_obj_t_570426639;
                               area: ptr lv_area_t_570426475): bool {.cdecl,
      importc: "lv_obj_area_is_visible".}
else:
  static :
    hint("Declaration of " & "lv_obj_area_is_visible" &
        " already exists, not redeclaring")
when not declared(lv_obj_is_visible):
  proc lv_obj_is_visible*(obj: ptr struct_lv_obj_t_570426639): bool {.cdecl,
      importc: "lv_obj_is_visible".}
else:
  static :
    hint("Declaration of " & "lv_obj_is_visible" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_ext_click_area):
  proc lv_obj_set_ext_click_area*(obj: ptr struct_lv_obj_t_570426639;
                                  size: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_obj_set_ext_click_area".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_ext_click_area" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_click_area):
  proc lv_obj_get_click_area*(obj: ptr struct_lv_obj_t_570426639;
                              area: ptr lv_area_t_570426475): void {.cdecl,
      importc: "lv_obj_get_click_area".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_click_area" &
        " already exists, not redeclaring")
when not declared(lv_obj_hit_test):
  proc lv_obj_hit_test*(obj: ptr struct_lv_obj_t_570426639;
                        point: ptr lv_point_t_570426471): bool {.cdecl,
      importc: "lv_obj_hit_test".}
else:
  static :
    hint("Declaration of " & "lv_obj_hit_test" &
        " already exists, not redeclaring")
when not declared(lv_clamp_width):
  proc lv_clamp_width*(width: lv_coord_t_570426467; min_width: lv_coord_t_570426467;
                       max_width: lv_coord_t_570426467; ref_width: lv_coord_t_570426467): lv_coord_t_570426467 {.
      cdecl, importc: "lv_clamp_width".}
else:
  static :
    hint("Declaration of " & "lv_clamp_width" &
        " already exists, not redeclaring")
when not declared(lv_clamp_height):
  proc lv_clamp_height*(height: lv_coord_t_570426467; min_height: lv_coord_t_570426467;
                        max_height: lv_coord_t_570426467; ref_height: lv_coord_t_570426467): lv_coord_t_570426467 {.
      cdecl, importc: "lv_clamp_height".}
else:
  static :
    hint("Declaration of " & "lv_clamp_height" &
        " already exists, not redeclaring")
when not declared(lv_gradient_calculate):
  proc lv_gradient_calculate*(dsc: ptr lv_grad_dsc_t_570426557;
                              range: lv_coord_t_570426467; frac: lv_coord_t_570426467): lv_grad_color_t_570426645 {.
      cdecl, importc: "lv_gradient_calculate".}
else:
  static :
    hint("Declaration of " & "lv_gradient_calculate" &
        " already exists, not redeclaring")
when not declared(lv_gradient_set_cache_size):
  proc lv_gradient_set_cache_size*(max_bytes: csize_t): void {.cdecl,
      importc: "lv_gradient_set_cache_size".}
else:
  static :
    hint("Declaration of " & "lv_gradient_set_cache_size" &
        " already exists, not redeclaring")
when not declared(lv_gradient_free_cache):
  proc lv_gradient_free_cache*(): void {.cdecl,
      importc: "lv_gradient_free_cache".}
else:
  static :
    hint("Declaration of " & "lv_gradient_free_cache" &
        " already exists, not redeclaring")
when not declared(lv_gradient_get):
  proc lv_gradient_get*(gradient: ptr lv_grad_dsc_t_570426557; w: lv_coord_t_570426467;
                        h: lv_coord_t_570426467): ptr lv_grad_t_570426649 {.
      cdecl, importc: "lv_gradient_get".}
else:
  static :
    hint("Declaration of " & "lv_gradient_get" &
        " already exists, not redeclaring")
when not declared(lv_gradient_cleanup):
  proc lv_gradient_cleanup*(grad: ptr lv_grad_t_570426649): void {.cdecl,
      importc: "lv_gradient_cleanup".}
else:
  static :
    hint("Declaration of " & "lv_gradient_cleanup" &
        " already exists, not redeclaring")
when not declared(lv_draw_rect_dsc_init):
  proc lv_draw_rect_dsc_init*(dsc: ptr lv_draw_rect_dsc_t_570426653): void {.
      cdecl, importc: "lv_draw_rect_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_rect_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_rect):
  proc lv_draw_rect*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                     dsc: ptr lv_draw_rect_dsc_t_570426653;
                     coords: ptr lv_area_t_570426475): void {.cdecl,
      importc: "lv_draw_rect".}
else:
  static :
    hint("Declaration of " & "lv_draw_rect" & " already exists, not redeclaring")
when not declared(lv_draw_label_dsc_init):
  proc lv_draw_label_dsc_init*(dsc: ptr lv_draw_label_dsc_t_570426659): void {.
      cdecl, importc: "lv_draw_label_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_label_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_label):
  proc lv_draw_label*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                      dsc: ptr lv_draw_label_dsc_t_570426659;
                      coords: ptr lv_area_t_570426475; txt: cstring;
                      hint: ptr lv_draw_label_hint_t_570426663): void {.cdecl,
      importc: "lv_draw_label".}
else:
  static :
    hint("Declaration of " & "lv_draw_label" &
        " already exists, not redeclaring")
when not declared(lv_draw_letter):
  proc lv_draw_letter*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                       dsc: ptr lv_draw_label_dsc_t_570426659;
                       pos_p: ptr lv_point_t_570426471; letter: uint32): void {.
      cdecl, importc: "lv_draw_letter".}
else:
  static :
    hint("Declaration of " & "lv_draw_letter" &
        " already exists, not redeclaring")
when not declared(lv_draw_img_dsc_init):
  proc lv_draw_img_dsc_init*(dsc: ptr lv_draw_img_dsc_t_570426667): void {.
      cdecl, importc: "lv_draw_img_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_img_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_img):
  proc lv_draw_img*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                    dsc: ptr lv_draw_img_dsc_t_570426667; coords: ptr lv_area_t_570426475;
                    src: pointer): void {.cdecl, importc: "lv_draw_img".}
else:
  static :
    hint("Declaration of " & "lv_draw_img" & " already exists, not redeclaring")
when not declared(lv_draw_img_decoded):
  proc lv_draw_img_decoded*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                            dsc: ptr lv_draw_img_dsc_t_570426667;
                            coords: ptr lv_area_t_570426475; map_p: ptr uint8;
                            color_format: lv_img_cf_t_570426581): void {.cdecl,
      importc: "lv_draw_img_decoded".}
else:
  static :
    hint("Declaration of " & "lv_draw_img_decoded" &
        " already exists, not redeclaring")
when not declared(lv_img_src_get_type):
  proc lv_img_src_get_type*(src: pointer): lv_img_src_t_570426615 {.cdecl,
      importc: "lv_img_src_get_type".}
else:
  static :
    hint("Declaration of " & "lv_img_src_get_type" &
        " already exists, not redeclaring")
when not declared(lv_img_cf_get_px_size):
  proc lv_img_cf_get_px_size*(cf: lv_img_cf_t_570426581): uint8 {.cdecl,
      importc: "lv_img_cf_get_px_size".}
else:
  static :
    hint("Declaration of " & "lv_img_cf_get_px_size" &
        " already exists, not redeclaring")
when not declared(lv_img_cf_is_chroma_keyed):
  proc lv_img_cf_is_chroma_keyed*(cf: lv_img_cf_t_570426581): bool {.cdecl,
      importc: "lv_img_cf_is_chroma_keyed".}
else:
  static :
    hint("Declaration of " & "lv_img_cf_is_chroma_keyed" &
        " already exists, not redeclaring")
when not declared(lv_img_cf_has_alpha):
  proc lv_img_cf_has_alpha*(cf: lv_img_cf_t_570426581): bool {.cdecl,
      importc: "lv_img_cf_has_alpha".}
else:
  static :
    hint("Declaration of " & "lv_img_cf_has_alpha" &
        " already exists, not redeclaring")
when not declared(lv_draw_line_dsc_init):
  proc lv_draw_line_dsc_init*(dsc: ptr lv_draw_line_dsc_t_570426671): void {.
      cdecl, importc: "lv_draw_line_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_line_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_line):
  proc lv_draw_line*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                     dsc: ptr lv_draw_line_dsc_t_570426671;
                     point1: ptr lv_point_t_570426471; point2: ptr lv_point_t_570426471): void {.
      cdecl, importc: "lv_draw_line".}
else:
  static :
    hint("Declaration of " & "lv_draw_line" & " already exists, not redeclaring")
when not declared(lv_draw_polygon):
  proc lv_draw_polygon*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                        draw_dsc: ptr lv_draw_rect_dsc_t_570426653;
                        points: ptr UncheckedArray[lv_point_t_570426471];
                        point_cnt: uint16): void {.cdecl,
      importc: "lv_draw_polygon".}
else:
  static :
    hint("Declaration of " & "lv_draw_polygon" &
        " already exists, not redeclaring")
when not declared(lv_draw_triangle):
  proc lv_draw_triangle*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                         draw_dsc: ptr lv_draw_rect_dsc_t_570426653;
                         points: ptr UncheckedArray[lv_point_t_570426471]): void {.
      cdecl, importc: "lv_draw_triangle".}
else:
  static :
    hint("Declaration of " & "lv_draw_triangle" &
        " already exists, not redeclaring")
when not declared(lv_draw_arc_dsc_init):
  proc lv_draw_arc_dsc_init*(dsc: ptr lv_draw_arc_dsc_t_570426675): void {.
      cdecl, importc: "lv_draw_arc_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_arc_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_arc):
  proc lv_draw_arc*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                    dsc: ptr lv_draw_arc_dsc_t_570426675;
                    center: ptr lv_point_t_570426471; radius: uint16;
                    start_angle: uint16; end_angle: uint16): void {.cdecl,
      importc: "lv_draw_arc".}
else:
  static :
    hint("Declaration of " & "lv_draw_arc" & " already exists, not redeclaring")
when not declared(lv_draw_arc_get_area):
  proc lv_draw_arc_get_area*(x: lv_coord_t_570426467; y: lv_coord_t_570426467;
                             radius: uint16; start_angle: uint16;
                             end_angle: uint16; w: lv_coord_t_570426467;
                             rounded: bool; area: ptr lv_area_t_570426475): void {.
      cdecl, importc: "lv_draw_arc_get_area".}
else:
  static :
    hint("Declaration of " & "lv_draw_arc_get_area" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_add):
  proc lv_draw_mask_add*(param: pointer; custom_id: pointer): int16 {.cdecl,
      importc: "lv_draw_mask_add".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_add" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_apply):
  proc lv_draw_mask_apply*(mask_buf: ptr lv_opa_t_570426521; abs_x: lv_coord_t_570426467;
                           abs_y: lv_coord_t_570426467; len: lv_coord_t_570426467): lv_draw_mask_res_t_570426677 {.
      cdecl, importc: "lv_draw_mask_apply".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_apply" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_apply_ids):
  proc lv_draw_mask_apply_ids*(mask_buf: ptr lv_opa_t_570426521;
                               abs_x: lv_coord_t_570426467; abs_y: lv_coord_t_570426467;
                               len: lv_coord_t_570426467; ids: ptr int16;
                               ids_count: int16): lv_draw_mask_res_t_570426677 {.
      cdecl, importc: "lv_draw_mask_apply_ids".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_apply_ids" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_remove_id):
  proc lv_draw_mask_remove_id*(id: int16): pointer {.cdecl,
      importc: "lv_draw_mask_remove_id".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_remove_id" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_remove_custom):
  proc lv_draw_mask_remove_custom*(custom_id: pointer): pointer {.cdecl,
      importc: "lv_draw_mask_remove_custom".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_remove_custom" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_free_param):
  proc lv_draw_mask_free_param*(p: pointer): void {.cdecl,
      importc: "lv_draw_mask_free_param".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_free_param" &
        " already exists, not redeclaring")
when not declared(internal_lv_draw_mask_cleanup):
  proc internal_lv_draw_mask_cleanup*(): void {.cdecl,
      importc: "_lv_draw_mask_cleanup".}
else:
  static :
    hint("Declaration of " & "internal_lv_draw_mask_cleanup" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_get_cnt):
  proc lv_draw_mask_get_cnt*(): uint8 {.cdecl, importc: "lv_draw_mask_get_cnt".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_get_cnt" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_is_any):
  proc lv_draw_mask_is_any*(a: ptr lv_area_t_570426475): bool {.cdecl,
      importc: "lv_draw_mask_is_any".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_is_any" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_line_points_init):
  proc lv_draw_mask_line_points_init*(param: ptr lv_draw_mask_line_param_t_570426697;
                                      p1x: lv_coord_t_570426467;
                                      p1y: lv_coord_t_570426467;
                                      p2x: lv_coord_t_570426467;
                                      p2y: lv_coord_t_570426467;
                                      side: lv_draw_mask_line_side_t_570426689): void {.
      cdecl, importc: "lv_draw_mask_line_points_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_line_points_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_line_angle_init):
  proc lv_draw_mask_line_angle_init*(param: ptr lv_draw_mask_line_param_t_570426697;
                                     p1x: lv_coord_t_570426467; py: lv_coord_t_570426467;
                                     angle: int16;
                                     side: lv_draw_mask_line_side_t_570426689): void {.
      cdecl, importc: "lv_draw_mask_line_angle_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_line_angle_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_angle_init):
  proc lv_draw_mask_angle_init*(param: ptr lv_draw_mask_angle_param_t_570426701;
                                vertex_x: lv_coord_t_570426467;
                                vertex_y: lv_coord_t_570426467;
                                start_angle: lv_coord_t_570426467;
                                end_angle: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_draw_mask_angle_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_angle_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_radius_init):
  proc lv_draw_mask_radius_init*(param: ptr lv_draw_mask_radius_param_t_570426711;
                                 rect: ptr lv_area_t_570426475;
                                 radius: lv_coord_t_570426467; inv: bool): void {.
      cdecl, importc: "lv_draw_mask_radius_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_radius_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_fade_init):
  proc lv_draw_mask_fade_init*(param: ptr lv_draw_mask_fade_param_t_570426715;
                               coords: ptr lv_area_t_570426475;
                               opa_top: lv_opa_t_570426521; y_top: lv_coord_t_570426467;
                               opa_bottom: lv_opa_t_570426521;
                               y_bottom: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_draw_mask_fade_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_fade_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_map_init):
  proc lv_draw_mask_map_init*(param: ptr lv_draw_mask_map_param_t_570426719;
                              coords: ptr lv_area_t_570426475; map: ptr lv_opa_t_570426521): void {.
      cdecl, importc: "lv_draw_mask_map_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_map_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_mask_polygon_init):
  proc lv_draw_mask_polygon_init*(param: ptr lv_draw_mask_polygon_param_t_570426723;
                                  points: ptr lv_point_t_570426471;
                                  point_cnt: uint16): void {.cdecl,
      importc: "lv_draw_mask_polygon_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_mask_polygon_init" &
        " already exists, not redeclaring")
when not declared(lv_draw_transform):
  proc lv_draw_transform*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                          dest_area: ptr lv_area_t_570426475; src_buf: pointer;
                          src_w: lv_coord_t_570426467; src_h: lv_coord_t_570426467;
                          src_stride: lv_coord_t_570426467;
                          draw_dsc: ptr lv_draw_img_dsc_t_570426667;
                          cf: lv_img_cf_t_570426581; cbuf: ptr lv_color_t_570426405;
                          abuf: ptr lv_opa_t_570426521): void {.cdecl,
      importc: "lv_draw_transform".}
else:
  static :
    hint("Declaration of " & "lv_draw_transform" &
        " already exists, not redeclaring")
when not declared(lv_draw_layer_create):
  proc lv_draw_layer_create*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                             layer_area: ptr lv_area_t_570426475;
                             flags: lv_draw_layer_flags_t_570426727): ptr struct_lv_draw_layer_ctx_t_570426729 {.
      cdecl, importc: "lv_draw_layer_create".}
else:
  static :
    hint("Declaration of " & "lv_draw_layer_create" &
        " already exists, not redeclaring")
when not declared(lv_draw_layer_adjust):
  proc lv_draw_layer_adjust*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                             layer_ctx: ptr struct_lv_draw_layer_ctx_t_570426729;
                             flags: lv_draw_layer_flags_t_570426727): void {.
      cdecl, importc: "lv_draw_layer_adjust".}
else:
  static :
    hint("Declaration of " & "lv_draw_layer_adjust" &
        " already exists, not redeclaring")
when not declared(lv_draw_layer_blend):
  proc lv_draw_layer_blend*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                            layer_ctx: ptr struct_lv_draw_layer_ctx_t_570426729;
                            draw_dsc: ptr lv_draw_img_dsc_t_570426667): void {.
      cdecl, importc: "lv_draw_layer_blend".}
else:
  static :
    hint("Declaration of " & "lv_draw_layer_blend" &
        " already exists, not redeclaring")
when not declared(lv_draw_layer_destroy):
  proc lv_draw_layer_destroy*(draw_ctx: ptr struct_lv_draw_ctx_t_570426655;
                              layer_ctx: ptr struct_lv_draw_layer_ctx_t_570426729): void {.
      cdecl, importc: "lv_draw_layer_destroy".}
else:
  static :
    hint("Declaration of " & "lv_draw_layer_destroy" &
        " already exists, not redeclaring")
when not declared(lv_draw_init):
  proc lv_draw_init*(): void {.cdecl, importc: "lv_draw_init".}
else:
  static :
    hint("Declaration of " & "lv_draw_init" & " already exists, not redeclaring")
when not declared(lv_draw_wait_for_finish):
  proc lv_draw_wait_for_finish*(draw_ctx: ptr lv_draw_ctx_t_570426737): void {.
      cdecl, importc: "lv_draw_wait_for_finish".}
else:
  static :
    hint("Declaration of " & "lv_draw_wait_for_finish" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_init):
  proc internal_lv_ll_init*(ll_p: ptr lv_ll_t_570426743; node_size: uint32): void {.
      cdecl, importc: "_lv_ll_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_init" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_ins_head):
  proc internal_lv_ll_ins_head*(ll_p: ptr lv_ll_t_570426743): pointer {.cdecl,
      importc: "_lv_ll_ins_head".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_ins_head" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_ins_prev):
  proc internal_lv_ll_ins_prev*(ll_p: ptr lv_ll_t_570426743; n_act: pointer): pointer {.
      cdecl, importc: "_lv_ll_ins_prev".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_ins_prev" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_ins_tail):
  proc internal_lv_ll_ins_tail*(ll_p: ptr lv_ll_t_570426743): pointer {.cdecl,
      importc: "_lv_ll_ins_tail".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_ins_tail" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_remove):
  proc internal_lv_ll_remove*(ll_p: ptr lv_ll_t_570426743; node_p: pointer): void {.
      cdecl, importc: "_lv_ll_remove".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_remove" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_clear):
  proc internal_lv_ll_clear*(ll_p: ptr lv_ll_t_570426743): void {.cdecl,
      importc: "_lv_ll_clear".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_clear" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_chg_list):
  proc internal_lv_ll_chg_list*(ll_ori_p: ptr lv_ll_t_570426743;
                                ll_new_p: ptr lv_ll_t_570426743; node: pointer;
                                head: bool): void {.cdecl,
      importc: "_lv_ll_chg_list".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_chg_list" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_get_head):
  proc internal_lv_ll_get_head*(ll_p: ptr lv_ll_t_570426743): pointer {.cdecl,
      importc: "_lv_ll_get_head".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_get_head" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_get_tail):
  proc internal_lv_ll_get_tail*(ll_p: ptr lv_ll_t_570426743): pointer {.cdecl,
      importc: "_lv_ll_get_tail".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_get_tail" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_get_next):
  proc internal_lv_ll_get_next*(ll_p: ptr lv_ll_t_570426743; n_act: pointer): pointer {.
      cdecl, importc: "_lv_ll_get_next".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_get_next" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_get_prev):
  proc internal_lv_ll_get_prev*(ll_p: ptr lv_ll_t_570426743; n_act: pointer): pointer {.
      cdecl, importc: "_lv_ll_get_prev".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_get_prev" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_get_len):
  proc internal_lv_ll_get_len*(ll_p: ptr lv_ll_t_570426743): uint32 {.cdecl,
      importc: "_lv_ll_get_len".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_get_len" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_move_before):
  proc internal_lv_ll_move_before*(ll_p: ptr lv_ll_t_570426743; n_act: pointer;
                                   n_after: pointer): void {.cdecl,
      importc: "_lv_ll_move_before".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_move_before" &
        " already exists, not redeclaring")
when not declared(internal_lv_ll_is_empty):
  proc internal_lv_ll_is_empty*(ll_p: ptr lv_ll_t_570426743): bool {.cdecl,
      importc: "_lv_ll_is_empty".}
else:
  static :
    hint("Declaration of " & "internal_lv_ll_is_empty" &
        " already exists, not redeclaring")
when not declared(lv_disp_drv_init):
  proc lv_disp_drv_init*(driver: ptr lv_disp_drv_t_570426755): void {.cdecl,
      importc: "lv_disp_drv_init".}
else:
  static :
    hint("Declaration of " & "lv_disp_drv_init" &
        " already exists, not redeclaring")
when not declared(lv_disp_draw_buf_init):
  proc lv_disp_draw_buf_init*(draw_buf: ptr lv_disp_draw_buf_t_570426747;
                              buf1: pointer; buf2: pointer;
                              size_in_px_cnt: uint32): void {.cdecl,
      importc: "lv_disp_draw_buf_init".}
else:
  static :
    hint("Declaration of " & "lv_disp_draw_buf_init" &
        " already exists, not redeclaring")
when not declared(lv_disp_drv_register):
  proc lv_disp_drv_register*(driver: ptr lv_disp_drv_t_570426755): ptr lv_disp_t_570426761 {.
      cdecl, importc: "lv_disp_drv_register".}
else:
  static :
    hint("Declaration of " & "lv_disp_drv_register" &
        " already exists, not redeclaring")
when not declared(lv_disp_drv_update):
  proc lv_disp_drv_update*(disp: ptr lv_disp_t_570426761;
                           new_drv: ptr lv_disp_drv_t_570426755): void {.cdecl,
      importc: "lv_disp_drv_update".}
else:
  static :
    hint("Declaration of " & "lv_disp_drv_update" &
        " already exists, not redeclaring")
when not declared(lv_disp_remove):
  proc lv_disp_remove*(disp: ptr lv_disp_t_570426761): void {.cdecl,
      importc: "lv_disp_remove".}
else:
  static :
    hint("Declaration of " & "lv_disp_remove" &
        " already exists, not redeclaring")
when not declared(lv_disp_set_default):
  proc lv_disp_set_default*(disp: ptr lv_disp_t_570426761): void {.cdecl,
      importc: "lv_disp_set_default".}
else:
  static :
    hint("Declaration of " & "lv_disp_set_default" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_default):
  proc lv_disp_get_default*(): ptr lv_disp_t_570426761 {.cdecl,
      importc: "lv_disp_get_default".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_default" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_hor_res):
  proc lv_disp_get_hor_res*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_hor_res".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_hor_res" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_ver_res):
  proc lv_disp_get_ver_res*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_ver_res".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_ver_res" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_physical_hor_res):
  proc lv_disp_get_physical_hor_res*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_physical_hor_res".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_physical_hor_res" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_physical_ver_res):
  proc lv_disp_get_physical_ver_res*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_physical_ver_res".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_physical_ver_res" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_offset_x):
  proc lv_disp_get_offset_x*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_offset_x".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_offset_x" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_offset_y):
  proc lv_disp_get_offset_y*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_offset_y".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_offset_y" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_antialiasing):
  proc lv_disp_get_antialiasing*(disp: ptr lv_disp_t_570426761): bool {.cdecl,
      importc: "lv_disp_get_antialiasing".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_antialiasing" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_dpi):
  proc lv_disp_get_dpi*(disp: ptr lv_disp_t_570426761): lv_coord_t_570426467 {.
      cdecl, importc: "lv_disp_get_dpi".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_dpi" &
        " already exists, not redeclaring")
when not declared(lv_disp_set_rotation):
  proc lv_disp_set_rotation*(disp: ptr lv_disp_t_570426761;
                             rotation: lv_disp_rot_t_570426751): void {.cdecl,
      importc: "lv_disp_set_rotation".}
else:
  static :
    hint("Declaration of " & "lv_disp_set_rotation" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_rotation):
  proc lv_disp_get_rotation*(disp: ptr lv_disp_t_570426761): lv_disp_rot_t_570426751 {.
      cdecl, importc: "lv_disp_get_rotation".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_rotation" &
        " already exists, not redeclaring")
when not declared(lv_disp_flush_ready):
  proc lv_disp_flush_ready*(disp_drv: ptr lv_disp_drv_t_570426755): void {.
      cdecl, importc: "lv_disp_flush_ready".}
else:
  static :
    hint("Declaration of " & "lv_disp_flush_ready" &
        " already exists, not redeclaring")
when not declared(lv_disp_flush_is_last):
  proc lv_disp_flush_is_last*(disp_drv: ptr lv_disp_drv_t_570426755): bool {.
      cdecl, importc: "lv_disp_flush_is_last".}
else:
  static :
    hint("Declaration of " & "lv_disp_flush_is_last" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_next):
  proc lv_disp_get_next*(disp: ptr lv_disp_t_570426761): ptr lv_disp_t_570426761 {.
      cdecl, importc: "lv_disp_get_next".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_next" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_draw_buf):
  proc lv_disp_get_draw_buf*(disp: ptr lv_disp_t_570426761): ptr lv_disp_draw_buf_t_570426747 {.
      cdecl, importc: "lv_disp_get_draw_buf".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_draw_buf" &
        " already exists, not redeclaring")
when not declared(lv_disp_drv_use_generic_set_px_cb):
  proc lv_disp_drv_use_generic_set_px_cb*(disp_drv: ptr lv_disp_drv_t_570426755;
      cf: lv_img_cf_t_570426581): void {.cdecl,
      importc: "lv_disp_drv_use_generic_set_px_cb".}
else:
  static :
    hint("Declaration of " & "lv_disp_drv_use_generic_set_px_cb" &
        " already exists, not redeclaring")
when not declared(lv_indev_drv_init):
  proc lv_indev_drv_init*(driver: ptr struct_lv_indev_drv_t_570426775): void {.
      cdecl, importc: "lv_indev_drv_init".}
else:
  static :
    hint("Declaration of " & "lv_indev_drv_init" &
        " already exists, not redeclaring")
when not declared(lv_indev_drv_register):
  proc lv_indev_drv_register*(driver: ptr struct_lv_indev_drv_t_570426775): ptr lv_indev_t_570426787 {.
      cdecl, importc: "lv_indev_drv_register".}
else:
  static :
    hint("Declaration of " & "lv_indev_drv_register" &
        " already exists, not redeclaring")
when not declared(lv_indev_drv_update):
  proc lv_indev_drv_update*(indev: ptr lv_indev_t_570426787;
                            new_drv: ptr struct_lv_indev_drv_t_570426775): void {.
      cdecl, importc: "lv_indev_drv_update".}
else:
  static :
    hint("Declaration of " & "lv_indev_drv_update" &
        " already exists, not redeclaring")
when not declared(lv_indev_delete):
  proc lv_indev_delete*(indev: ptr lv_indev_t_570426787): void {.cdecl,
      importc: "lv_indev_delete".}
else:
  static :
    hint("Declaration of " & "lv_indev_delete" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_next):
  proc lv_indev_get_next*(indev: ptr lv_indev_t_570426787): ptr lv_indev_t_570426787 {.
      cdecl, importc: "lv_indev_get_next".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_next" &
        " already exists, not redeclaring")
when not declared(internal_lv_indev_read):
  proc internal_lv_indev_read*(indev: ptr lv_indev_t_570426787;
                               data: ptr lv_indev_data_t_570426773): void {.
      cdecl, importc: "_lv_indev_read".}
else:
  static :
    hint("Declaration of " & "internal_lv_indev_read" &
        " already exists, not redeclaring")
when not declared(lv_obj_del):
  proc lv_obj_del*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_del".}
else:
  static :
    hint("Declaration of " & "lv_obj_del" & " already exists, not redeclaring")
when not declared(lv_obj_clean):
  proc lv_obj_clean*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_clean".}
else:
  static :
    hint("Declaration of " & "lv_obj_clean" & " already exists, not redeclaring")
when not declared(lv_obj_del_delayed):
  proc lv_obj_del_delayed*(obj: ptr struct_lv_obj_t_570426639; delay_ms: uint32): void {.
      cdecl, importc: "lv_obj_del_delayed".}
else:
  static :
    hint("Declaration of " & "lv_obj_del_delayed" &
        " already exists, not redeclaring")
when not declared(lv_obj_del_anim_ready_cb):
  proc lv_obj_del_anim_ready_cb*(a: ptr lv_anim_t_570426457): void {.cdecl,
      importc: "lv_obj_del_anim_ready_cb".}
else:
  static :
    hint("Declaration of " & "lv_obj_del_anim_ready_cb" &
        " already exists, not redeclaring")
when not declared(lv_obj_del_async):
  proc lv_obj_del_async*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_del_async".}
else:
  static :
    hint("Declaration of " & "lv_obj_del_async" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_parent):
  proc lv_obj_set_parent*(obj: ptr struct_lv_obj_t_570426639;
                          parent: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_set_parent".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_parent" &
        " already exists, not redeclaring")
when not declared(lv_obj_swap):
  proc lv_obj_swap*(obj1: ptr struct_lv_obj_t_570426639;
                    obj2: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_swap".}
else:
  static :
    hint("Declaration of " & "lv_obj_swap" & " already exists, not redeclaring")
when not declared(lv_obj_move_to_index):
  proc lv_obj_move_to_index*(obj: ptr struct_lv_obj_t_570426639; index: int32): void {.
      cdecl, importc: "lv_obj_move_to_index".}
else:
  static :
    hint("Declaration of " & "lv_obj_move_to_index" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_screen):
  proc lv_obj_get_screen*(obj: ptr struct_lv_obj_t_570426639): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_obj_get_screen".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_screen" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_disp):
  proc lv_obj_get_disp*(obj: ptr struct_lv_obj_t_570426639): ptr lv_disp_t_570426761 {.
      cdecl, importc: "lv_obj_get_disp".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_disp" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_parent):
  proc lv_obj_get_parent*(obj: ptr struct_lv_obj_t_570426639): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_obj_get_parent".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_parent" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_child):
  proc lv_obj_get_child*(obj: ptr struct_lv_obj_t_570426639; id: int32): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_obj_get_child".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_child" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_child_cnt):
  proc lv_obj_get_child_cnt*(obj: ptr struct_lv_obj_t_570426639): uint32 {.
      cdecl, importc: "lv_obj_get_child_cnt".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_child_cnt" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_index):
  proc lv_obj_get_index*(obj: ptr struct_lv_obj_t_570426639): uint32 {.cdecl,
      importc: "lv_obj_get_index".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_index" &
        " already exists, not redeclaring")
when not declared(lv_obj_tree_walk):
  proc lv_obj_tree_walk*(start_obj: ptr struct_lv_obj_t_570426639;
                         cb: lv_obj_tree_walk_cb_t_570426803; user_data: pointer): void {.
      cdecl, importc: "lv_obj_tree_walk".}
else:
  static :
    hint("Declaration of " & "lv_obj_tree_walk" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_scrollbar_mode):
  proc lv_obj_set_scrollbar_mode*(obj: ptr struct_lv_obj_t_570426639;
                                  mode: lv_scrollbar_mode_t_570426805): void {.
      cdecl, importc: "lv_obj_set_scrollbar_mode".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_scrollbar_mode" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_scroll_dir):
  proc lv_obj_set_scroll_dir*(obj: ptr struct_lv_obj_t_570426639; dir: lv_dir_t_570426479): void {.
      cdecl, importc: "lv_obj_set_scroll_dir".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_scroll_dir" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_scroll_snap_x):
  proc lv_obj_set_scroll_snap_x*(obj: ptr struct_lv_obj_t_570426639;
                                 align: lv_scroll_snap_t_570426807): void {.
      cdecl, importc: "lv_obj_set_scroll_snap_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_scroll_snap_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_scroll_snap_y):
  proc lv_obj_set_scroll_snap_y*(obj: ptr struct_lv_obj_t_570426639;
                                 align: lv_scroll_snap_t_570426807): void {.
      cdecl, importc: "lv_obj_set_scroll_snap_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_scroll_snap_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scrollbar_mode):
  proc lv_obj_get_scrollbar_mode*(obj: ptr struct_lv_obj_t_570426639): lv_scrollbar_mode_t_570426805 {.
      cdecl, importc: "lv_obj_get_scrollbar_mode".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scrollbar_mode" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_dir):
  proc lv_obj_get_scroll_dir*(obj: ptr struct_lv_obj_t_570426639): lv_dir_t_570426479 {.
      cdecl, importc: "lv_obj_get_scroll_dir".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_dir" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_snap_x):
  proc lv_obj_get_scroll_snap_x*(obj: ptr struct_lv_obj_t_570426639): lv_scroll_snap_t_570426807 {.
      cdecl, importc: "lv_obj_get_scroll_snap_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_snap_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_snap_y):
  proc lv_obj_get_scroll_snap_y*(obj: ptr struct_lv_obj_t_570426639): lv_scroll_snap_t_570426807 {.
      cdecl, importc: "lv_obj_get_scroll_snap_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_snap_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_x):
  proc lv_obj_get_scroll_x*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_scroll_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_y):
  proc lv_obj_get_scroll_y*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_scroll_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_top):
  proc lv_obj_get_scroll_top*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_scroll_top".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_top" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_bottom):
  proc lv_obj_get_scroll_bottom*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_scroll_bottom".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_bottom" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_left):
  proc lv_obj_get_scroll_left*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_scroll_left".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_left" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_right):
  proc lv_obj_get_scroll_right*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_get_scroll_right".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_right" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scroll_end):
  proc lv_obj_get_scroll_end*(obj: ptr struct_lv_obj_t_570426639;
                              end_arg: ptr lv_point_t_570426471): void {.cdecl,
      importc: "lv_obj_get_scroll_end".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scroll_end" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_by):
  proc lv_obj_scroll_by*(obj: ptr struct_lv_obj_t_570426639; x: lv_coord_t_570426467;
                         y: lv_coord_t_570426467; anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_scroll_by".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_by" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_by_bounded):
  proc lv_obj_scroll_by_bounded*(obj: ptr struct_lv_obj_t_570426639;
                                 dx: lv_coord_t_570426467; dy: lv_coord_t_570426467;
                                 anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_scroll_by_bounded".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_by_bounded" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_to):
  proc lv_obj_scroll_to*(obj: ptr struct_lv_obj_t_570426639; x: lv_coord_t_570426467;
                         y: lv_coord_t_570426467; anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_scroll_to".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_to" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_to_x):
  proc lv_obj_scroll_to_x*(obj: ptr struct_lv_obj_t_570426639; x: lv_coord_t_570426467;
                           anim_en: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_obj_scroll_to_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_to_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_to_y):
  proc lv_obj_scroll_to_y*(obj: ptr struct_lv_obj_t_570426639; y: lv_coord_t_570426467;
                           anim_en: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_obj_scroll_to_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_to_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_to_view):
  proc lv_obj_scroll_to_view*(obj: ptr struct_lv_obj_t_570426639;
                              anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_scroll_to_view".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_to_view" &
        " already exists, not redeclaring")
when not declared(lv_obj_scroll_to_view_recursive):
  proc lv_obj_scroll_to_view_recursive*(obj: ptr struct_lv_obj_t_570426639;
                                        anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_scroll_to_view_recursive".}
else:
  static :
    hint("Declaration of " & "lv_obj_scroll_to_view_recursive" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_scroll_by_raw):
  proc internal_lv_obj_scroll_by_raw*(obj: ptr struct_lv_obj_t_570426639;
                                      x: lv_coord_t_570426467; y: lv_coord_t_570426467): lv_res_t_570426407 {.
      cdecl, importc: "_lv_obj_scroll_by_raw".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_scroll_by_raw" &
        " already exists, not redeclaring")
when not declared(lv_obj_is_scrolling):
  proc lv_obj_is_scrolling*(obj: ptr struct_lv_obj_t_570426639): bool {.cdecl,
      importc: "lv_obj_is_scrolling".}
else:
  static :
    hint("Declaration of " & "lv_obj_is_scrolling" &
        " already exists, not redeclaring")
when not declared(lv_obj_update_snap):
  proc lv_obj_update_snap*(obj: ptr struct_lv_obj_t_570426639;
                           anim_en: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_obj_update_snap".}
else:
  static :
    hint("Declaration of " & "lv_obj_update_snap" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_scrollbar_area):
  proc lv_obj_get_scrollbar_area*(obj: ptr struct_lv_obj_t_570426639;
                                  hor: ptr lv_area_t_570426475;
                                  ver: ptr lv_area_t_570426475): void {.cdecl,
      importc: "lv_obj_get_scrollbar_area".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_scrollbar_area" &
        " already exists, not redeclaring")
when not declared(lv_obj_scrollbar_invalidate):
  proc lv_obj_scrollbar_invalidate*(obj: ptr struct_lv_obj_t_570426639): void {.
      cdecl, importc: "lv_obj_scrollbar_invalidate".}
else:
  static :
    hint("Declaration of " & "lv_obj_scrollbar_invalidate" &
        " already exists, not redeclaring")
when not declared(lv_obj_readjust_scroll):
  proc lv_obj_readjust_scroll*(obj: ptr struct_lv_obj_t_570426639;
                               anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_readjust_scroll".}
else:
  static :
    hint("Declaration of " & "lv_obj_readjust_scroll" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_style_init):
  proc internal_lv_obj_style_init*(): void {.cdecl,
      importc: "_lv_obj_style_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_style_init" &
        " already exists, not redeclaring")
when not declared(lv_obj_add_style):
  proc lv_obj_add_style*(obj: ptr struct_lv_obj_t_570426639;
                         style: ptr lv_style_t_570426579;
                         selector: lv_style_selector_t_570426813): void {.cdecl,
      importc: "lv_obj_add_style".}
else:
  static :
    hint("Declaration of " & "lv_obj_add_style" &
        " already exists, not redeclaring")
when not declared(lv_obj_remove_style):
  proc lv_obj_remove_style*(obj: ptr struct_lv_obj_t_570426639;
                            style: ptr lv_style_t_570426579;
                            selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_remove_style".}
else:
  static :
    hint("Declaration of " & "lv_obj_remove_style" &
        " already exists, not redeclaring")
when not declared(lv_obj_report_style_change):
  proc lv_obj_report_style_change*(style: ptr lv_style_t_570426579): void {.
      cdecl, importc: "lv_obj_report_style_change".}
else:
  static :
    hint("Declaration of " & "lv_obj_report_style_change" &
        " already exists, not redeclaring")
when not declared(lv_obj_refresh_style):
  proc lv_obj_refresh_style*(obj: ptr struct_lv_obj_t_570426639;
                             part: lv_part_t_570426791; prop: lv_style_prop_t_570426565): void {.
      cdecl, importc: "lv_obj_refresh_style".}
else:
  static :
    hint("Declaration of " & "lv_obj_refresh_style" &
        " already exists, not redeclaring")
when not declared(lv_obj_enable_style_refresh):
  proc lv_obj_enable_style_refresh*(en: bool): void {.cdecl,
      importc: "lv_obj_enable_style_refresh".}
else:
  static :
    hint("Declaration of " & "lv_obj_enable_style_refresh" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_style_prop):
  proc lv_obj_get_style_prop*(obj: ptr struct_lv_obj_t_570426639;
                              part: lv_part_t_570426791; prop: lv_style_prop_t_570426565): lv_style_value_t_570426561 {.
      cdecl, importc: "lv_obj_get_style_prop".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_style_prop" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_local_style_prop):
  proc lv_obj_set_local_style_prop*(obj: ptr struct_lv_obj_t_570426639;
                                    prop: lv_style_prop_t_570426565;
                                    value: lv_style_value_t_570426561;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_local_style_prop".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_local_style_prop" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_local_style_prop_meta):
  proc lv_obj_set_local_style_prop_meta*(obj: ptr struct_lv_obj_t_570426639;
      prop: lv_style_prop_t_570426565; meta: uint16;
      selector: lv_style_selector_t_570426813): void {.cdecl,
      importc: "lv_obj_set_local_style_prop_meta".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_local_style_prop_meta" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_local_style_prop):
  proc lv_obj_get_local_style_prop*(obj: ptr struct_lv_obj_t_570426639;
                                    prop: lv_style_prop_t_570426565;
                                    value: ptr lv_style_value_t_570426561;
                                    selector: lv_style_selector_t_570426813): lv_style_res_t_570426567 {.
      cdecl, importc: "lv_obj_get_local_style_prop".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_local_style_prop" &
        " already exists, not redeclaring")
when not declared(lv_obj_remove_local_style_prop):
  proc lv_obj_remove_local_style_prop*(obj: ptr struct_lv_obj_t_570426639;
                                       prop: lv_style_prop_t_570426565;
                                       selector: lv_style_selector_t_570426813): bool {.
      cdecl, importc: "lv_obj_remove_local_style_prop".}
else:
  static :
    hint("Declaration of " & "lv_obj_remove_local_style_prop" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_style_apply_color_filter):
  proc internal_lv_obj_style_apply_color_filter*(obj: ptr struct_lv_obj_t_570426639;
      part: uint32; v: lv_style_value_t_570426561): lv_style_value_t_570426561 {.
      cdecl, importc: "_lv_obj_style_apply_color_filter".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_style_apply_color_filter" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_style_create_transition):
  proc internal_lv_obj_style_create_transition*(obj: ptr struct_lv_obj_t_570426639;
      part: lv_part_t_570426791; prev_state: lv_state_t_570426789;
      new_state: lv_state_t_570426789;
      tr: ptr internal_lv_obj_style_transition_dsc_t_570426821): void {.cdecl,
      importc: "_lv_obj_style_create_transition".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_style_create_transition" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_style_state_compare):
  proc internal_lv_obj_style_state_compare*(obj: ptr struct_lv_obj_t_570426639;
      state1: lv_state_t_570426789; state2: lv_state_t_570426789): internal_lv_style_state_cmp_t_570426811 {.
      cdecl, importc: "_lv_obj_style_state_compare".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_style_state_compare" &
        " already exists, not redeclaring")
when not declared(lv_obj_fade_in):
  proc lv_obj_fade_in*(obj: ptr struct_lv_obj_t_570426639; time: uint32;
                       delay: uint32): void {.cdecl, importc: "lv_obj_fade_in".}
else:
  static :
    hint("Declaration of " & "lv_obj_fade_in" &
        " already exists, not redeclaring")
when not declared(lv_obj_fade_out):
  proc lv_obj_fade_out*(obj: ptr struct_lv_obj_t_570426639; time: uint32;
                        delay: uint32): void {.cdecl, importc: "lv_obj_fade_out".}
else:
  static :
    hint("Declaration of " & "lv_obj_fade_out" &
        " already exists, not redeclaring")
when not declared(lv_obj_style_get_selector_state):
  proc lv_obj_style_get_selector_state*(selector: lv_style_selector_t_570426813): lv_state_t_570426789 {.
      cdecl, importc: "lv_obj_style_get_selector_state".}
else:
  static :
    hint("Declaration of " & "lv_obj_style_get_selector_state" &
        " already exists, not redeclaring")
when not declared(lv_obj_style_get_selector_part):
  proc lv_obj_style_get_selector_part*(selector: lv_style_selector_t_570426813): lv_part_t_570426791 {.
      cdecl, importc: "lv_obj_style_get_selector_part".}
else:
  static :
    hint("Declaration of " & "lv_obj_style_get_selector_part" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_width):
  proc lv_obj_set_style_width*(obj: ptr struct_lv_obj_t_570426639;
                               value: lv_coord_t_570426467;
                               selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_min_width):
  proc lv_obj_set_style_min_width*(obj: ptr struct_lv_obj_t_570426639;
                                   value: lv_coord_t_570426467;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_min_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_min_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_max_width):
  proc lv_obj_set_style_max_width*(obj: ptr struct_lv_obj_t_570426639;
                                   value: lv_coord_t_570426467;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_max_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_max_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_height):
  proc lv_obj_set_style_height*(obj: ptr struct_lv_obj_t_570426639;
                                value: lv_coord_t_570426467;
                                selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_min_height):
  proc lv_obj_set_style_min_height*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_coord_t_570426467;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_min_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_min_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_max_height):
  proc lv_obj_set_style_max_height*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_coord_t_570426467;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_max_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_max_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_x):
  proc lv_obj_set_style_x*(obj: ptr struct_lv_obj_t_570426639;
                           value: lv_coord_t_570426467;
                           selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_y):
  proc lv_obj_set_style_y*(obj: ptr struct_lv_obj_t_570426639;
                           value: lv_coord_t_570426467;
                           selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_align):
  proc lv_obj_set_style_align*(obj: ptr struct_lv_obj_t_570426639;
                               value: lv_align_t_570426477;
                               selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transform_width):
  proc lv_obj_set_style_transform_width*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transform_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transform_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transform_height):
  proc lv_obj_set_style_transform_height*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transform_height".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transform_height" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_translate_x):
  proc lv_obj_set_style_translate_x*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_coord_t_570426467;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_translate_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_translate_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_translate_y):
  proc lv_obj_set_style_translate_y*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_coord_t_570426467;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_translate_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_translate_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transform_zoom):
  proc lv_obj_set_style_transform_zoom*(obj: ptr struct_lv_obj_t_570426639;
                                        value: lv_coord_t_570426467;
                                        selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transform_zoom".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transform_zoom" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transform_angle):
  proc lv_obj_set_style_transform_angle*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transform_angle".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transform_angle" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transform_pivot_x):
  proc lv_obj_set_style_transform_pivot_x*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transform_pivot_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transform_pivot_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transform_pivot_y):
  proc lv_obj_set_style_transform_pivot_y*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transform_pivot_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transform_pivot_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_pad_top):
  proc lv_obj_set_style_pad_top*(obj: ptr struct_lv_obj_t_570426639;
                                 value: lv_coord_t_570426467;
                                 selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_pad_top".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_pad_top" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_pad_bottom):
  proc lv_obj_set_style_pad_bottom*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_coord_t_570426467;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_pad_bottom".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_pad_bottom" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_pad_left):
  proc lv_obj_set_style_pad_left*(obj: ptr struct_lv_obj_t_570426639;
                                  value: lv_coord_t_570426467;
                                  selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_pad_left".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_pad_left" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_pad_right):
  proc lv_obj_set_style_pad_right*(obj: ptr struct_lv_obj_t_570426639;
                                   value: lv_coord_t_570426467;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_pad_right".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_pad_right" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_pad_row):
  proc lv_obj_set_style_pad_row*(obj: ptr struct_lv_obj_t_570426639;
                                 value: lv_coord_t_570426467;
                                 selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_pad_row".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_pad_row" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_pad_column):
  proc lv_obj_set_style_pad_column*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_coord_t_570426467;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_pad_column".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_pad_column" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_color):
  proc lv_obj_set_style_bg_color*(obj: ptr struct_lv_obj_t_570426639;
                                  value: lv_color_t_570426405;
                                  selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_opa):
  proc lv_obj_set_style_bg_opa*(obj: ptr struct_lv_obj_t_570426639;
                                value: lv_opa_t_570426521;
                                selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_grad_color):
  proc lv_obj_set_style_bg_grad_color*(obj: ptr struct_lv_obj_t_570426639;
                                       value: lv_color_t_570426405;
                                       selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_grad_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_grad_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_grad_dir):
  proc lv_obj_set_style_bg_grad_dir*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_grad_dir_t_570426547;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_grad_dir".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_grad_dir" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_main_stop):
  proc lv_obj_set_style_bg_main_stop*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_coord_t_570426467;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_main_stop".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_main_stop" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_grad_stop):
  proc lv_obj_set_style_bg_grad_stop*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_coord_t_570426467;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_grad_stop".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_grad_stop" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_grad):
  proc lv_obj_set_style_bg_grad*(obj: ptr struct_lv_obj_t_570426639;
                                 value: ptr lv_grad_dsc_t_570426557;
                                 selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_grad".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_grad" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_dither_mode):
  proc lv_obj_set_style_bg_dither_mode*(obj: ptr struct_lv_obj_t_570426639;
                                        value: lv_dither_mode_t_570426549;
                                        selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_dither_mode".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_dither_mode" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_img_src):
  proc lv_obj_set_style_bg_img_src*(obj: ptr struct_lv_obj_t_570426639;
                                    value: pointer;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_img_src".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_img_src" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_img_opa):
  proc lv_obj_set_style_bg_img_opa*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_opa_t_570426521;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_img_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_img_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_img_recolor):
  proc lv_obj_set_style_bg_img_recolor*(obj: ptr struct_lv_obj_t_570426639;
                                        value: lv_color_t_570426405;
                                        selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_img_recolor".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_img_recolor" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_img_recolor_opa):
  proc lv_obj_set_style_bg_img_recolor_opa*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_opa_t_570426521; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_img_recolor_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_img_recolor_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_bg_img_tiled):
  proc lv_obj_set_style_bg_img_tiled*(obj: ptr struct_lv_obj_t_570426639;
                                      value: bool; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_bg_img_tiled".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_bg_img_tiled" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_border_color):
  proc lv_obj_set_style_border_color*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_color_t_570426405;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_border_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_border_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_border_opa):
  proc lv_obj_set_style_border_opa*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_opa_t_570426521;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_border_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_border_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_border_width):
  proc lv_obj_set_style_border_width*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_coord_t_570426467;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_border_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_border_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_border_side):
  proc lv_obj_set_style_border_side*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_border_side_t_570426545;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_border_side".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_border_side" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_border_post):
  proc lv_obj_set_style_border_post*(obj: ptr struct_lv_obj_t_570426639;
                                     value: bool; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_border_post".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_border_post" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_outline_width):
  proc lv_obj_set_style_outline_width*(obj: ptr struct_lv_obj_t_570426639;
                                       value: lv_coord_t_570426467;
                                       selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_outline_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_outline_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_outline_color):
  proc lv_obj_set_style_outline_color*(obj: ptr struct_lv_obj_t_570426639;
                                       value: lv_color_t_570426405;
                                       selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_outline_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_outline_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_outline_opa):
  proc lv_obj_set_style_outline_opa*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_opa_t_570426521;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_outline_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_outline_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_outline_pad):
  proc lv_obj_set_style_outline_pad*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_coord_t_570426467;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_outline_pad".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_outline_pad" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_shadow_width):
  proc lv_obj_set_style_shadow_width*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_coord_t_570426467;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_shadow_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_shadow_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_shadow_ofs_x):
  proc lv_obj_set_style_shadow_ofs_x*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_coord_t_570426467;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_shadow_ofs_x".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_shadow_ofs_x" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_shadow_ofs_y):
  proc lv_obj_set_style_shadow_ofs_y*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_coord_t_570426467;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_shadow_ofs_y".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_shadow_ofs_y" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_shadow_spread):
  proc lv_obj_set_style_shadow_spread*(obj: ptr struct_lv_obj_t_570426639;
                                       value: lv_coord_t_570426467;
                                       selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_shadow_spread".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_shadow_spread" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_shadow_color):
  proc lv_obj_set_style_shadow_color*(obj: ptr struct_lv_obj_t_570426639;
                                      value: lv_color_t_570426405;
                                      selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_shadow_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_shadow_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_shadow_opa):
  proc lv_obj_set_style_shadow_opa*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_opa_t_570426521;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_shadow_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_shadow_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_img_opa):
  proc lv_obj_set_style_img_opa*(obj: ptr struct_lv_obj_t_570426639;
                                 value: lv_opa_t_570426521;
                                 selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_img_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_img_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_img_recolor):
  proc lv_obj_set_style_img_recolor*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_color_t_570426405;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_img_recolor".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_img_recolor" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_img_recolor_opa):
  proc lv_obj_set_style_img_recolor_opa*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_opa_t_570426521; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_img_recolor_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_img_recolor_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_line_width):
  proc lv_obj_set_style_line_width*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_coord_t_570426467;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_line_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_line_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_line_dash_width):
  proc lv_obj_set_style_line_dash_width*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_line_dash_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_line_dash_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_line_dash_gap):
  proc lv_obj_set_style_line_dash_gap*(obj: ptr struct_lv_obj_t_570426639;
                                       value: lv_coord_t_570426467;
                                       selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_line_dash_gap".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_line_dash_gap" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_line_rounded):
  proc lv_obj_set_style_line_rounded*(obj: ptr struct_lv_obj_t_570426639;
                                      value: bool; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_line_rounded".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_line_rounded" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_line_color):
  proc lv_obj_set_style_line_color*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_color_t_570426405;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_line_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_line_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_line_opa):
  proc lv_obj_set_style_line_opa*(obj: ptr struct_lv_obj_t_570426639;
                                  value: lv_opa_t_570426521;
                                  selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_line_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_line_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_arc_width):
  proc lv_obj_set_style_arc_width*(obj: ptr struct_lv_obj_t_570426639;
                                   value: lv_coord_t_570426467;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_arc_width".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_arc_width" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_arc_rounded):
  proc lv_obj_set_style_arc_rounded*(obj: ptr struct_lv_obj_t_570426639;
                                     value: bool; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_arc_rounded".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_arc_rounded" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_arc_color):
  proc lv_obj_set_style_arc_color*(obj: ptr struct_lv_obj_t_570426639;
                                   value: lv_color_t_570426405;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_arc_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_arc_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_arc_opa):
  proc lv_obj_set_style_arc_opa*(obj: ptr struct_lv_obj_t_570426639;
                                 value: lv_opa_t_570426521;
                                 selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_arc_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_arc_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_arc_img_src):
  proc lv_obj_set_style_arc_img_src*(obj: ptr struct_lv_obj_t_570426639;
                                     value: pointer;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_arc_img_src".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_arc_img_src" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_color):
  proc lv_obj_set_style_text_color*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_color_t_570426405;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_color".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_color" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_opa):
  proc lv_obj_set_style_text_opa*(obj: ptr struct_lv_obj_t_570426639;
                                  value: lv_opa_t_570426521;
                                  selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_font):
  proc lv_obj_set_style_text_font*(obj: ptr struct_lv_obj_t_570426639;
                                   value: ptr lv_font_t_570426497;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_font".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_font" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_letter_space):
  proc lv_obj_set_style_text_letter_space*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_letter_space".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_letter_space" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_line_space):
  proc lv_obj_set_style_text_line_space*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_line_space".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_line_space" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_decor):
  proc lv_obj_set_style_text_decor*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_text_decor_t_570426543;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_decor".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_decor" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_text_align):
  proc lv_obj_set_style_text_align*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_text_align_t_570426537;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_text_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_text_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_radius):
  proc lv_obj_set_style_radius*(obj: ptr struct_lv_obj_t_570426639;
                                value: lv_coord_t_570426467;
                                selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_radius".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_radius" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_clip_corner):
  proc lv_obj_set_style_clip_corner*(obj: ptr struct_lv_obj_t_570426639;
                                     value: bool; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_clip_corner".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_clip_corner" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_opa):
  proc lv_obj_set_style_opa*(obj: ptr struct_lv_obj_t_570426639;
                             value: lv_opa_t_570426521;
                             selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_opa_layered):
  proc lv_obj_set_style_opa_layered*(obj: ptr struct_lv_obj_t_570426639;
                                     value: lv_opa_t_570426521;
                                     selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_opa_layered".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_opa_layered" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_color_filter_dsc):
  proc lv_obj_set_style_color_filter_dsc*(obj: ptr struct_lv_obj_t_570426639;
      value: ptr lv_color_filter_dsc_t_570426527; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_color_filter_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_color_filter_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_color_filter_opa):
  proc lv_obj_set_style_color_filter_opa*(obj: ptr struct_lv_obj_t_570426639;
      value: lv_opa_t_570426521; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_color_filter_opa".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_color_filter_opa" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_anim):
  proc lv_obj_set_style_anim*(obj: ptr struct_lv_obj_t_570426639;
                              value: ptr lv_anim_t_570426457;
                              selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_anim".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_anim" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_anim_time):
  proc lv_obj_set_style_anim_time*(obj: ptr struct_lv_obj_t_570426639;
                                   value: uint32; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_anim_time".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_anim_time" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_anim_speed):
  proc lv_obj_set_style_anim_speed*(obj: ptr struct_lv_obj_t_570426639;
                                    value: uint32; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_anim_speed".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_anim_speed" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_transition):
  proc lv_obj_set_style_transition*(obj: ptr struct_lv_obj_t_570426639;
                                    value: ptr lv_style_transition_dsc_t_570426571;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_transition".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_transition" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_blend_mode):
  proc lv_obj_set_style_blend_mode*(obj: ptr struct_lv_obj_t_570426639;
                                    value: lv_blend_mode_t_570426541;
                                    selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_blend_mode".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_blend_mode" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_layout):
  proc lv_obj_set_style_layout*(obj: ptr struct_lv_obj_t_570426639;
                                value: uint16; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_layout".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_layout" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_base_dir):
  proc lv_obj_set_style_base_dir*(obj: ptr struct_lv_obj_t_570426639;
                                  value: lv_base_dir_t_570426539;
                                  selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_base_dir".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_base_dir" &
        " already exists, not redeclaring")
when not declared(lv_obj_calculate_style_text_align):
  proc lv_obj_calculate_style_text_align*(obj: ptr struct_lv_obj_t_570426639;
      part: lv_part_t_570426791; txt: cstring): lv_text_align_t_570426537 {.
      cdecl, importc: "lv_obj_calculate_style_text_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_calculate_style_text_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_style_opa_recursive):
  proc lv_obj_get_style_opa_recursive*(obj: ptr struct_lv_obj_t_570426639;
                                       part: lv_part_t_570426791): lv_opa_t_570426521 {.
      cdecl, importc: "lv_obj_get_style_opa_recursive".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_style_opa_recursive" &
        " already exists, not redeclaring")
when not declared(lv_obj_init_draw_rect_dsc):
  proc lv_obj_init_draw_rect_dsc*(obj: ptr struct_lv_obj_t_570426639;
                                  part: uint32; draw_dsc: ptr lv_draw_rect_dsc_t_570426653): void {.
      cdecl, importc: "lv_obj_init_draw_rect_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_init_draw_rect_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_init_draw_label_dsc):
  proc lv_obj_init_draw_label_dsc*(obj: ptr struct_lv_obj_t_570426639;
                                   part: uint32;
                                   draw_dsc: ptr lv_draw_label_dsc_t_570426659): void {.
      cdecl, importc: "lv_obj_init_draw_label_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_init_draw_label_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_init_draw_img_dsc):
  proc lv_obj_init_draw_img_dsc*(obj: ptr struct_lv_obj_t_570426639;
                                 part: uint32; draw_dsc: ptr lv_draw_img_dsc_t_570426667): void {.
      cdecl, importc: "lv_obj_init_draw_img_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_init_draw_img_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_init_draw_line_dsc):
  proc lv_obj_init_draw_line_dsc*(obj: ptr struct_lv_obj_t_570426639;
                                  part: uint32; draw_dsc: ptr lv_draw_line_dsc_t_570426671): void {.
      cdecl, importc: "lv_obj_init_draw_line_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_init_draw_line_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_init_draw_arc_dsc):
  proc lv_obj_init_draw_arc_dsc*(obj: ptr struct_lv_obj_t_570426639;
                                 part: uint32; draw_dsc: ptr lv_draw_arc_dsc_t_570426675): void {.
      cdecl, importc: "lv_obj_init_draw_arc_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_init_draw_arc_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_calculate_ext_draw_size):
  proc lv_obj_calculate_ext_draw_size*(obj: ptr struct_lv_obj_t_570426639;
                                       part: uint32): lv_coord_t_570426467 {.
      cdecl, importc: "lv_obj_calculate_ext_draw_size".}
else:
  static :
    hint("Declaration of " & "lv_obj_calculate_ext_draw_size" &
        " already exists, not redeclaring")
when not declared(lv_obj_draw_dsc_init):
  proc lv_obj_draw_dsc_init*(dsc: ptr lv_obj_draw_part_dsc_t_570426835;
                             draw_ctx: ptr lv_draw_ctx_t_570426737): void {.
      cdecl, importc: "lv_obj_draw_dsc_init".}
else:
  static :
    hint("Declaration of " & "lv_obj_draw_dsc_init" &
        " already exists, not redeclaring")
when not declared(lv_obj_draw_part_check_type):
  proc lv_obj_draw_part_check_type*(dsc: ptr lv_obj_draw_part_dsc_t_570426835;
                                    class_p: ptr struct_lv_obj_class_t_570426833;
                                    type_arg: uint32): bool {.cdecl,
      importc: "lv_obj_draw_part_check_type".}
else:
  static :
    hint("Declaration of " & "lv_obj_draw_part_check_type" &
        " already exists, not redeclaring")
when not declared(lv_obj_refresh_ext_draw_size):
  proc lv_obj_refresh_ext_draw_size*(obj: ptr struct_lv_obj_t_570426639): void {.
      cdecl, importc: "lv_obj_refresh_ext_draw_size".}
else:
  static :
    hint("Declaration of " & "lv_obj_refresh_ext_draw_size" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_get_ext_draw_size):
  proc internal_lv_obj_get_ext_draw_size*(obj: ptr struct_lv_obj_t_570426639): lv_coord_t_570426467 {.
      cdecl, importc: "_lv_obj_get_ext_draw_size".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_get_ext_draw_size" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_get_layer_type):
  proc internal_lv_obj_get_layer_type*(obj: ptr struct_lv_obj_t_570426639): lv_layer_type_t_570426829 {.
      cdecl, importc: "_lv_obj_get_layer_type".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_get_layer_type" &
        " already exists, not redeclaring")
when not declared(lv_obj_class_create_obj):
  proc lv_obj_class_create_obj*(class_p: ptr struct_lv_obj_class_t_570426833;
                                parent: ptr struct_lv_obj_t_570426639): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_obj_class_create_obj".}
else:
  static :
    hint("Declaration of " & "lv_obj_class_create_obj" &
        " already exists, not redeclaring")
when not declared(lv_obj_class_init_obj):
  proc lv_obj_class_init_obj*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_obj_class_init_obj".}
else:
  static :
    hint("Declaration of " & "lv_obj_class_init_obj" &
        " already exists, not redeclaring")
when not declared(internal_lv_obj_destruct):
  proc internal_lv_obj_destruct*(obj: ptr struct_lv_obj_t_570426639): void {.
      cdecl, importc: "_lv_obj_destruct".}
else:
  static :
    hint("Declaration of " & "internal_lv_obj_destruct" &
        " already exists, not redeclaring")
when not declared(lv_obj_is_editable):
  proc lv_obj_is_editable*(obj: ptr struct_lv_obj_t_570426639): bool {.cdecl,
      importc: "lv_obj_is_editable".}
else:
  static :
    hint("Declaration of " & "lv_obj_is_editable" &
        " already exists, not redeclaring")
when not declared(lv_obj_is_group_def):
  proc lv_obj_is_group_def*(obj: ptr struct_lv_obj_t_570426639): bool {.cdecl,
      importc: "lv_obj_is_group_def".}
else:
  static :
    hint("Declaration of " & "lv_obj_is_group_def" &
        " already exists, not redeclaring")
when not declared(lv_event_send):
  proc lv_event_send*(obj: ptr struct_lv_obj_t_570426639;
                      event_code: lv_event_code_t_570426853; param: pointer): lv_res_t_570426407 {.
      cdecl, importc: "lv_event_send".}
else:
  static :
    hint("Declaration of " & "lv_event_send" &
        " already exists, not redeclaring")
when not declared(lv_obj_event_base):
  proc lv_obj_event_base*(class_p: ptr lv_obj_class_t_570426849;
                          e: ptr lv_event_t_570426855): lv_res_t_570426407 {.
      cdecl, importc: "lv_obj_event_base".}
else:
  static :
    hint("Declaration of " & "lv_obj_event_base" &
        " already exists, not redeclaring")
when not declared(lv_event_get_target):
  proc lv_event_get_target*(e: ptr lv_event_t_570426855): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_event_get_target".}
else:
  static :
    hint("Declaration of " & "lv_event_get_target" &
        " already exists, not redeclaring")
when not declared(lv_event_get_current_target):
  proc lv_event_get_current_target*(e: ptr lv_event_t_570426855): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_event_get_current_target".}
else:
  static :
    hint("Declaration of " & "lv_event_get_current_target" &
        " already exists, not redeclaring")
when not declared(lv_event_get_code):
  proc lv_event_get_code*(e: ptr lv_event_t_570426855): lv_event_code_t_570426853 {.
      cdecl, importc: "lv_event_get_code".}
else:
  static :
    hint("Declaration of " & "lv_event_get_code" &
        " already exists, not redeclaring")
when not declared(lv_event_get_param):
  proc lv_event_get_param*(e: ptr lv_event_t_570426855): pointer {.cdecl,
      importc: "lv_event_get_param".}
else:
  static :
    hint("Declaration of " & "lv_event_get_param" &
        " already exists, not redeclaring")
when not declared(lv_event_get_user_data):
  proc lv_event_get_user_data*(e: ptr lv_event_t_570426855): pointer {.cdecl,
      importc: "lv_event_get_user_data".}
else:
  static :
    hint("Declaration of " & "lv_event_get_user_data" &
        " already exists, not redeclaring")
when not declared(lv_event_stop_bubbling):
  proc lv_event_stop_bubbling*(e: ptr lv_event_t_570426855): void {.cdecl,
      importc: "lv_event_stop_bubbling".}
else:
  static :
    hint("Declaration of " & "lv_event_stop_bubbling" &
        " already exists, not redeclaring")
when not declared(lv_event_stop_processing):
  proc lv_event_stop_processing*(e: ptr lv_event_t_570426855): void {.cdecl,
      importc: "lv_event_stop_processing".}
else:
  static :
    hint("Declaration of " & "lv_event_stop_processing" &
        " already exists, not redeclaring")
when not declared(lv_event_register_id):
  proc lv_event_register_id*(): uint32 {.cdecl, importc: "lv_event_register_id".}
else:
  static :
    hint("Declaration of " & "lv_event_register_id" &
        " already exists, not redeclaring")
when not declared(internal_lv_event_mark_deleted):
  proc internal_lv_event_mark_deleted*(obj: ptr struct_lv_obj_t_570426639): void {.
      cdecl, importc: "_lv_event_mark_deleted".}
else:
  static :
    hint("Declaration of " & "internal_lv_event_mark_deleted" &
        " already exists, not redeclaring")
when not declared(lv_obj_add_event_cb):
  proc lv_obj_add_event_cb*(obj: ptr struct_lv_obj_t_570426639;
                            event_cb: lv_event_cb_t_570426857;
                            filter: lv_event_code_t_570426853;
                            user_data: pointer): ptr struct_lv_event_dsc_t {.
      cdecl, importc: "lv_obj_add_event_cb".}
else:
  static :
    hint("Declaration of " & "lv_obj_add_event_cb" &
        " already exists, not redeclaring")
when not declared(lv_obj_remove_event_cb):
  proc lv_obj_remove_event_cb*(obj: ptr struct_lv_obj_t_570426639;
                               event_cb: lv_event_cb_t_570426857): bool {.cdecl,
      importc: "lv_obj_remove_event_cb".}
else:
  static :
    hint("Declaration of " & "lv_obj_remove_event_cb" &
        " already exists, not redeclaring")
when not declared(lv_obj_remove_event_cb_with_user_data):
  proc lv_obj_remove_event_cb_with_user_data*(obj: ptr struct_lv_obj_t_570426639;
      event_cb: lv_event_cb_t_570426857; event_user_data: pointer): bool {.
      cdecl, importc: "lv_obj_remove_event_cb_with_user_data".}
else:
  static :
    hint("Declaration of " & "lv_obj_remove_event_cb_with_user_data" &
        " already exists, not redeclaring")
when not declared(lv_obj_remove_event_dsc):
  proc lv_obj_remove_event_dsc*(obj: ptr struct_lv_obj_t_570426639;
                                event_dsc: ptr struct_lv_event_dsc_t): bool {.
      cdecl, importc: "lv_obj_remove_event_dsc".}
else:
  static :
    hint("Declaration of " & "lv_obj_remove_event_dsc" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_event_user_data):
  proc lv_obj_get_event_user_data*(obj: ptr struct_lv_obj_t_570426639;
                                   event_cb: lv_event_cb_t_570426857): pointer {.
      cdecl, importc: "lv_obj_get_event_user_data".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_event_user_data" &
        " already exists, not redeclaring")
when not declared(lv_event_get_indev):
  proc lv_event_get_indev*(e: ptr lv_event_t_570426855): ptr lv_indev_t_570426787 {.
      cdecl, importc: "lv_event_get_indev".}
else:
  static :
    hint("Declaration of " & "lv_event_get_indev" &
        " already exists, not redeclaring")
when not declared(lv_event_get_draw_part_dsc):
  proc lv_event_get_draw_part_dsc*(e: ptr lv_event_t_570426855): ptr lv_obj_draw_part_dsc_t_570426835 {.
      cdecl, importc: "lv_event_get_draw_part_dsc".}
else:
  static :
    hint("Declaration of " & "lv_event_get_draw_part_dsc" &
        " already exists, not redeclaring")
when not declared(lv_event_get_draw_ctx):
  proc lv_event_get_draw_ctx*(e: ptr lv_event_t_570426855): ptr lv_draw_ctx_t_570426737 {.
      cdecl, importc: "lv_event_get_draw_ctx".}
else:
  static :
    hint("Declaration of " & "lv_event_get_draw_ctx" &
        " already exists, not redeclaring")
when not declared(lv_event_get_old_size):
  proc lv_event_get_old_size*(e: ptr lv_event_t_570426855): ptr lv_area_t_570426475 {.
      cdecl, importc: "lv_event_get_old_size".}
else:
  static :
    hint("Declaration of " & "lv_event_get_old_size" &
        " already exists, not redeclaring")
when not declared(lv_event_get_key):
  proc lv_event_get_key*(e: ptr lv_event_t_570426855): uint32 {.cdecl,
      importc: "lv_event_get_key".}
else:
  static :
    hint("Declaration of " & "lv_event_get_key" &
        " already exists, not redeclaring")
when not declared(lv_event_get_scroll_anim):
  proc lv_event_get_scroll_anim*(e: ptr lv_event_t_570426855): ptr lv_anim_t_570426457 {.
      cdecl, importc: "lv_event_get_scroll_anim".}
else:
  static :
    hint("Declaration of " & "lv_event_get_scroll_anim" &
        " already exists, not redeclaring")
when not declared(lv_event_set_ext_draw_size):
  proc lv_event_set_ext_draw_size*(e: ptr lv_event_t_570426855; size: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_event_set_ext_draw_size".}
else:
  static :
    hint("Declaration of " & "lv_event_set_ext_draw_size" &
        " already exists, not redeclaring")
when not declared(lv_event_get_self_size_info):
  proc lv_event_get_self_size_info*(e: ptr lv_event_t_570426855): ptr lv_point_t_570426471 {.
      cdecl, importc: "lv_event_get_self_size_info".}
else:
  static :
    hint("Declaration of " & "lv_event_get_self_size_info" &
        " already exists, not redeclaring")
when not declared(lv_event_get_hit_test_info):
  proc lv_event_get_hit_test_info*(e: ptr lv_event_t_570426855): ptr lv_hit_test_info_t_570426861 {.
      cdecl, importc: "lv_event_get_hit_test_info".}
else:
  static :
    hint("Declaration of " & "lv_event_get_hit_test_info" &
        " already exists, not redeclaring")
when not declared(lv_event_get_cover_area):
  proc lv_event_get_cover_area*(e: ptr lv_event_t_570426855): ptr lv_area_t_570426475 {.
      cdecl, importc: "lv_event_get_cover_area".}
else:
  static :
    hint("Declaration of " & "lv_event_get_cover_area" &
        " already exists, not redeclaring")
when not declared(lv_event_set_cover_res):
  proc lv_event_set_cover_res*(e: ptr lv_event_t_570426855; res: lv_cover_res_t_570426825): void {.
      cdecl, importc: "lv_event_set_cover_res".}
else:
  static :
    hint("Declaration of " & "lv_event_set_cover_res" &
        " already exists, not redeclaring")
when not declared(internal_lv_group_init):
  proc internal_lv_group_init*(): void {.cdecl, importc: "_lv_group_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_group_init" &
        " already exists, not redeclaring")
when not declared(lv_group_create):
  proc lv_group_create*(): ptr lv_group_t_570426873 {.cdecl,
      importc: "lv_group_create".}
else:
  static :
    hint("Declaration of " & "lv_group_create" &
        " already exists, not redeclaring")
when not declared(lv_group_del):
  proc lv_group_del*(group: ptr lv_group_t_570426873): void {.cdecl,
      importc: "lv_group_del".}
else:
  static :
    hint("Declaration of " & "lv_group_del" & " already exists, not redeclaring")
when not declared(lv_group_set_default):
  proc lv_group_set_default*(group: ptr lv_group_t_570426873): void {.cdecl,
      importc: "lv_group_set_default".}
else:
  static :
    hint("Declaration of " & "lv_group_set_default" &
        " already exists, not redeclaring")
when not declared(lv_group_get_default):
  proc lv_group_get_default*(): ptr lv_group_t_570426873 {.cdecl,
      importc: "lv_group_get_default".}
else:
  static :
    hint("Declaration of " & "lv_group_get_default" &
        " already exists, not redeclaring")
when not declared(lv_group_add_obj):
  proc lv_group_add_obj*(group: ptr lv_group_t_570426873;
                         obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_group_add_obj".}
else:
  static :
    hint("Declaration of " & "lv_group_add_obj" &
        " already exists, not redeclaring")
when not declared(lv_group_swap_obj):
  proc lv_group_swap_obj*(obj1: ptr struct_lv_obj_t_570426639;
                          obj2: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_group_swap_obj".}
else:
  static :
    hint("Declaration of " & "lv_group_swap_obj" &
        " already exists, not redeclaring")
when not declared(lv_group_remove_obj):
  proc lv_group_remove_obj*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_group_remove_obj".}
else:
  static :
    hint("Declaration of " & "lv_group_remove_obj" &
        " already exists, not redeclaring")
when not declared(lv_group_remove_all_objs):
  proc lv_group_remove_all_objs*(group: ptr lv_group_t_570426873): void {.cdecl,
      importc: "lv_group_remove_all_objs".}
else:
  static :
    hint("Declaration of " & "lv_group_remove_all_objs" &
        " already exists, not redeclaring")
when not declared(lv_group_focus_obj):
  proc lv_group_focus_obj*(obj: ptr struct_lv_obj_t_570426639): void {.cdecl,
      importc: "lv_group_focus_obj".}
else:
  static :
    hint("Declaration of " & "lv_group_focus_obj" &
        " already exists, not redeclaring")
when not declared(lv_group_focus_next):
  proc lv_group_focus_next*(group: ptr lv_group_t_570426873): void {.cdecl,
      importc: "lv_group_focus_next".}
else:
  static :
    hint("Declaration of " & "lv_group_focus_next" &
        " already exists, not redeclaring")
when not declared(lv_group_focus_prev):
  proc lv_group_focus_prev*(group: ptr lv_group_t_570426873): void {.cdecl,
      importc: "lv_group_focus_prev".}
else:
  static :
    hint("Declaration of " & "lv_group_focus_prev" &
        " already exists, not redeclaring")
when not declared(lv_group_focus_freeze):
  proc lv_group_focus_freeze*(group: ptr lv_group_t_570426873; en: bool): void {.
      cdecl, importc: "lv_group_focus_freeze".}
else:
  static :
    hint("Declaration of " & "lv_group_focus_freeze" &
        " already exists, not redeclaring")
when not declared(lv_group_send_data):
  proc lv_group_send_data*(group: ptr lv_group_t_570426873; c: uint32): lv_res_t_570426407 {.
      cdecl, importc: "lv_group_send_data".}
else:
  static :
    hint("Declaration of " & "lv_group_send_data" &
        " already exists, not redeclaring")
when not declared(lv_group_set_focus_cb):
  proc lv_group_set_focus_cb*(group: ptr lv_group_t_570426873;
                              focus_cb: lv_group_focus_cb_t_570426869): void {.
      cdecl, importc: "lv_group_set_focus_cb".}
else:
  static :
    hint("Declaration of " & "lv_group_set_focus_cb" &
        " already exists, not redeclaring")
when not declared(lv_group_set_edge_cb):
  proc lv_group_set_edge_cb*(group: ptr lv_group_t_570426873;
                             edge_cb: lv_group_edge_cb_t_570426871): void {.
      cdecl, importc: "lv_group_set_edge_cb".}
else:
  static :
    hint("Declaration of " & "lv_group_set_edge_cb" &
        " already exists, not redeclaring")
when not declared(lv_group_set_refocus_policy):
  proc lv_group_set_refocus_policy*(group: ptr lv_group_t_570426873;
                                    policy: lv_group_refocus_policy_t_570426877): void {.
      cdecl, importc: "lv_group_set_refocus_policy".}
else:
  static :
    hint("Declaration of " & "lv_group_set_refocus_policy" &
        " already exists, not redeclaring")
when not declared(lv_group_set_editing):
  proc lv_group_set_editing*(group: ptr lv_group_t_570426873; edit: bool): void {.
      cdecl, importc: "lv_group_set_editing".}
else:
  static :
    hint("Declaration of " & "lv_group_set_editing" &
        " already exists, not redeclaring")
when not declared(lv_group_set_wrap):
  proc lv_group_set_wrap*(group: ptr lv_group_t_570426873; en: bool): void {.
      cdecl, importc: "lv_group_set_wrap".}
else:
  static :
    hint("Declaration of " & "lv_group_set_wrap" &
        " already exists, not redeclaring")
when not declared(lv_group_get_focused):
  proc lv_group_get_focused*(group: ptr lv_group_t_570426873): ptr struct_lv_obj_t_570426639 {.
      cdecl, importc: "lv_group_get_focused".}
else:
  static :
    hint("Declaration of " & "lv_group_get_focused" &
        " already exists, not redeclaring")
when not declared(lv_group_get_focus_cb):
  proc lv_group_get_focus_cb*(group: ptr lv_group_t_570426873): lv_group_focus_cb_t_570426869 {.
      cdecl, importc: "lv_group_get_focus_cb".}
else:
  static :
    hint("Declaration of " & "lv_group_get_focus_cb" &
        " already exists, not redeclaring")
when not declared(lv_group_get_edge_cb):
  proc lv_group_get_edge_cb*(group: ptr lv_group_t_570426873): lv_group_edge_cb_t_570426871 {.
      cdecl, importc: "lv_group_get_edge_cb".}
else:
  static :
    hint("Declaration of " & "lv_group_get_edge_cb" &
        " already exists, not redeclaring")
when not declared(lv_group_get_editing):
  proc lv_group_get_editing*(group: ptr lv_group_t_570426873): bool {.cdecl,
      importc: "lv_group_get_editing".}
else:
  static :
    hint("Declaration of " & "lv_group_get_editing" &
        " already exists, not redeclaring")
when not declared(lv_group_get_wrap):
  proc lv_group_get_wrap*(group: ptr lv_group_t_570426873): bool {.cdecl,
      importc: "lv_group_get_wrap".}
else:
  static :
    hint("Declaration of " & "lv_group_get_wrap" &
        " already exists, not redeclaring")
when not declared(lv_group_get_obj_count):
  proc lv_group_get_obj_count*(group: ptr lv_group_t_570426873): uint32 {.cdecl,
      importc: "lv_group_get_obj_count".}
else:
  static :
    hint("Declaration of " & "lv_group_get_obj_count" &
        " already exists, not redeclaring")
when not declared(lv_obj_class):
  var lv_obj_class* {.importc: "lv_obj_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_obj_class" & " already exists, not redeclaring")
when not declared(lv_init):
  proc lv_init*(): void {.cdecl, importc: "lv_init".}
else:
  static :
    hint("Declaration of " & "lv_init" & " already exists, not redeclaring")
when not declared(lv_deinit):
  proc lv_deinit*(): void {.cdecl, importc: "lv_deinit".}
else:
  static :
    hint("Declaration of " & "lv_deinit" & " already exists, not redeclaring")
when not declared(lv_is_initialized):
  proc lv_is_initialized*(): bool {.cdecl, importc: "lv_is_initialized".}
else:
  static :
    hint("Declaration of " & "lv_is_initialized" &
        " already exists, not redeclaring")
when not declared(lv_obj_create):
  proc lv_obj_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_obj_create".}
else:
  static :
    hint("Declaration of " & "lv_obj_create" &
        " already exists, not redeclaring")
when not declared(lv_obj_add_flag):
  proc lv_obj_add_flag*(obj: ptr lv_obj_t_570426883; f: lv_obj_flag_t_570426793): void {.
      cdecl, importc: "lv_obj_add_flag".}
else:
  static :
    hint("Declaration of " & "lv_obj_add_flag" &
        " already exists, not redeclaring")
when not declared(lv_obj_clear_flag):
  proc lv_obj_clear_flag*(obj: ptr lv_obj_t_570426883; f: lv_obj_flag_t_570426793): void {.
      cdecl, importc: "lv_obj_clear_flag".}
else:
  static :
    hint("Declaration of " & "lv_obj_clear_flag" &
        " already exists, not redeclaring")
when not declared(lv_obj_add_state):
  proc lv_obj_add_state*(obj: ptr lv_obj_t_570426883; state: lv_state_t_570426789): void {.
      cdecl, importc: "lv_obj_add_state".}
else:
  static :
    hint("Declaration of " & "lv_obj_add_state" &
        " already exists, not redeclaring")
when not declared(lv_obj_clear_state):
  proc lv_obj_clear_state*(obj: ptr lv_obj_t_570426883; state: lv_state_t_570426789): void {.
      cdecl, importc: "lv_obj_clear_state".}
else:
  static :
    hint("Declaration of " & "lv_obj_clear_state" &
        " already exists, not redeclaring")
when not declared(lv_obj_has_flag):
  proc lv_obj_has_flag*(obj: ptr lv_obj_t_570426883; f: lv_obj_flag_t_570426793): bool {.
      cdecl, importc: "lv_obj_has_flag".}
else:
  static :
    hint("Declaration of " & "lv_obj_has_flag" &
        " already exists, not redeclaring")
when not declared(lv_obj_has_flag_any):
  proc lv_obj_has_flag_any*(obj: ptr lv_obj_t_570426883; f: lv_obj_flag_t_570426793): bool {.
      cdecl, importc: "lv_obj_has_flag_any".}
else:
  static :
    hint("Declaration of " & "lv_obj_has_flag_any" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_state):
  proc lv_obj_get_state*(obj: ptr lv_obj_t_570426883): lv_state_t_570426789 {.
      cdecl, importc: "lv_obj_get_state".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_state" &
        " already exists, not redeclaring")
when not declared(lv_obj_has_state):
  proc lv_obj_has_state*(obj: ptr lv_obj_t_570426883; state: lv_state_t_570426789): bool {.
      cdecl, importc: "lv_obj_has_state".}
else:
  static :
    hint("Declaration of " & "lv_obj_has_state" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_group):
  proc lv_obj_get_group*(obj: ptr lv_obj_t_570426883): pointer {.cdecl,
      importc: "lv_obj_get_group".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_group" &
        " already exists, not redeclaring")
when not declared(lv_obj_allocate_spec_attr):
  proc lv_obj_allocate_spec_attr*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_obj_allocate_spec_attr".}
else:
  static :
    hint("Declaration of " & "lv_obj_allocate_spec_attr" &
        " already exists, not redeclaring")
when not declared(lv_obj_check_type):
  proc lv_obj_check_type*(obj: ptr lv_obj_t_570426883;
                          class_p: ptr lv_obj_class_t_570426849): bool {.cdecl,
      importc: "lv_obj_check_type".}
else:
  static :
    hint("Declaration of " & "lv_obj_check_type" &
        " already exists, not redeclaring")
when not declared(lv_obj_has_class):
  proc lv_obj_has_class*(obj: ptr lv_obj_t_570426883;
                         class_p: ptr lv_obj_class_t_570426849): bool {.cdecl,
      importc: "lv_obj_has_class".}
else:
  static :
    hint("Declaration of " & "lv_obj_has_class" &
        " already exists, not redeclaring")
when not declared(lv_obj_get_class):
  proc lv_obj_get_class*(obj: ptr lv_obj_t_570426883): ptr lv_obj_class_t_570426849 {.
      cdecl, importc: "lv_obj_get_class".}
else:
  static :
    hint("Declaration of " & "lv_obj_get_class" &
        " already exists, not redeclaring")
when not declared(lv_obj_is_valid):
  proc lv_obj_is_valid*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_obj_is_valid".}
else:
  static :
    hint("Declaration of " & "lv_obj_is_valid" &
        " already exists, not redeclaring")
when not declared(lv_indev_read_timer_cb):
  proc lv_indev_read_timer_cb*(timer: ptr lv_timer_t_570426419): void {.cdecl,
      importc: "lv_indev_read_timer_cb".}
else:
  static :
    hint("Declaration of " & "lv_indev_read_timer_cb" &
        " already exists, not redeclaring")
when not declared(lv_indev_enable):
  proc lv_indev_enable*(indev: ptr lv_indev_t_570426787; en: bool): void {.
      cdecl, importc: "lv_indev_enable".}
else:
  static :
    hint("Declaration of " & "lv_indev_enable" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_act):
  proc lv_indev_get_act*(): ptr lv_indev_t_570426787 {.cdecl,
      importc: "lv_indev_get_act".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_act" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_type):
  proc lv_indev_get_type*(indev: ptr lv_indev_t_570426787): lv_indev_type_t_570426765 {.
      cdecl, importc: "lv_indev_get_type".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_type" &
        " already exists, not redeclaring")
when not declared(lv_indev_reset):
  proc lv_indev_reset*(indev: ptr lv_indev_t_570426787; obj: ptr lv_obj_t_570426883): void {.
      cdecl, importc: "lv_indev_reset".}
else:
  static :
    hint("Declaration of " & "lv_indev_reset" &
        " already exists, not redeclaring")
when not declared(lv_indev_reset_long_press):
  proc lv_indev_reset_long_press*(indev: ptr lv_indev_t_570426787): void {.
      cdecl, importc: "lv_indev_reset_long_press".}
else:
  static :
    hint("Declaration of " & "lv_indev_reset_long_press" &
        " already exists, not redeclaring")
when not declared(lv_indev_set_cursor):
  proc lv_indev_set_cursor*(indev: ptr lv_indev_t_570426787;
                            cur_obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_indev_set_cursor".}
else:
  static :
    hint("Declaration of " & "lv_indev_set_cursor" &
        " already exists, not redeclaring")
when not declared(lv_indev_set_group):
  proc lv_indev_set_group*(indev: ptr lv_indev_t_570426787;
                           group: ptr lv_group_t_570426873): void {.cdecl,
      importc: "lv_indev_set_group".}
else:
  static :
    hint("Declaration of " & "lv_indev_set_group" &
        " already exists, not redeclaring")
when not declared(lv_indev_set_button_points):
  proc lv_indev_set_button_points*(indev: ptr lv_indev_t_570426787;
                                   points: ptr UncheckedArray[lv_point_t_570426471]): void {.
      cdecl, importc: "lv_indev_set_button_points".}
else:
  static :
    hint("Declaration of " & "lv_indev_set_button_points" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_point):
  proc lv_indev_get_point*(indev: ptr lv_indev_t_570426787;
                           point: ptr lv_point_t_570426471): void {.cdecl,
      importc: "lv_indev_get_point".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_point" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_gesture_dir):
  proc lv_indev_get_gesture_dir*(indev: ptr lv_indev_t_570426787): lv_dir_t_570426479 {.
      cdecl, importc: "lv_indev_get_gesture_dir".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_gesture_dir" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_key):
  proc lv_indev_get_key*(indev: ptr lv_indev_t_570426787): uint32 {.cdecl,
      importc: "lv_indev_get_key".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_key" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_scroll_dir):
  proc lv_indev_get_scroll_dir*(indev: ptr lv_indev_t_570426787): lv_dir_t_570426479 {.
      cdecl, importc: "lv_indev_get_scroll_dir".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_scroll_dir" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_scroll_obj):
  proc lv_indev_get_scroll_obj*(indev: ptr lv_indev_t_570426787): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_indev_get_scroll_obj".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_scroll_obj" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_vect):
  proc lv_indev_get_vect*(indev: ptr lv_indev_t_570426787; point: ptr lv_point_t_570426471): void {.
      cdecl, importc: "lv_indev_get_vect".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_vect" &
        " already exists, not redeclaring")
when not declared(lv_indev_wait_release):
  proc lv_indev_wait_release*(indev: ptr lv_indev_t_570426787): void {.cdecl,
      importc: "lv_indev_wait_release".}
else:
  static :
    hint("Declaration of " & "lv_indev_wait_release" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_obj_act):
  proc lv_indev_get_obj_act*(): ptr lv_obj_t_570426883 {.cdecl,
      importc: "lv_indev_get_obj_act".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_obj_act" &
        " already exists, not redeclaring")
when not declared(lv_indev_get_read_timer):
  proc lv_indev_get_read_timer*(indev: ptr lv_disp_t_570426761): ptr lv_timer_t_570426419 {.
      cdecl, importc: "lv_indev_get_read_timer".}
else:
  static :
    hint("Declaration of " & "lv_indev_get_read_timer" &
        " already exists, not redeclaring")
when not declared(lv_indev_search_obj):
  proc lv_indev_search_obj*(obj: ptr lv_obj_t_570426883; point: ptr lv_point_t_570426471): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_indev_search_obj".}
else:
  static :
    hint("Declaration of " & "lv_indev_search_obj" &
        " already exists, not redeclaring")
when not declared(internal_lv_refr_init):
  proc internal_lv_refr_init*(): void {.cdecl, importc: "_lv_refr_init".}
else:
  static :
    hint("Declaration of " & "internal_lv_refr_init" &
        " already exists, not redeclaring")
when not declared(lv_refr_now):
  proc lv_refr_now*(disp: ptr lv_disp_t_570426761): void {.cdecl,
      importc: "lv_refr_now".}
else:
  static :
    hint("Declaration of " & "lv_refr_now" & " already exists, not redeclaring")
when not declared(lv_obj_redraw):
  proc lv_obj_redraw*(draw_ctx: ptr lv_draw_ctx_t_570426737; obj: ptr lv_obj_t_570426883): void {.
      cdecl, importc: "lv_obj_redraw".}
else:
  static :
    hint("Declaration of " & "lv_obj_redraw" &
        " already exists, not redeclaring")
when not declared(internal_lv_inv_area):
  proc internal_lv_inv_area*(disp: ptr lv_disp_t_570426761;
                             area_p: ptr lv_area_t_570426475): void {.cdecl,
      importc: "_lv_inv_area".}
else:
  static :
    hint("Declaration of " & "internal_lv_inv_area" &
        " already exists, not redeclaring")
when not declared(internal_lv_refr_get_disp_refreshing):
  proc internal_lv_refr_get_disp_refreshing*(): ptr lv_disp_t_570426761 {.cdecl,
      importc: "_lv_refr_get_disp_refreshing".}
else:
  static :
    hint("Declaration of " & "internal_lv_refr_get_disp_refreshing" &
        " already exists, not redeclaring")
when not declared(internal_lv_refr_set_disp_refreshing):
  proc internal_lv_refr_set_disp_refreshing*(disp: ptr lv_disp_t_570426761): void {.
      cdecl, importc: "_lv_refr_set_disp_refreshing".}
else:
  static :
    hint("Declaration of " & "internal_lv_refr_set_disp_refreshing" &
        " already exists, not redeclaring")
when not declared(internal_lv_disp_refr_timer):
  proc internal_lv_disp_refr_timer*(timer: ptr lv_timer_t_570426419): void {.
      cdecl, importc: "_lv_disp_refr_timer".}
else:
  static :
    hint("Declaration of " & "internal_lv_disp_refr_timer" &
        " already exists, not redeclaring")
when not declared(lv_theme_get_from_obj):
  proc lv_theme_get_from_obj*(obj: ptr lv_obj_t_570426883): ptr lv_theme_t_570426887 {.
      cdecl, importc: "lv_theme_get_from_obj".}
else:
  static :
    hint("Declaration of " & "lv_theme_get_from_obj" &
        " already exists, not redeclaring")
when not declared(lv_theme_apply):
  proc lv_theme_apply*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_theme_apply".}
else:
  static :
    hint("Declaration of " & "lv_theme_apply" &
        " already exists, not redeclaring")
when not declared(lv_theme_set_parent):
  proc lv_theme_set_parent*(new_theme: ptr lv_theme_t_570426887;
                            parent: ptr lv_theme_t_570426887): void {.cdecl,
      importc: "lv_theme_set_parent".}
else:
  static :
    hint("Declaration of " & "lv_theme_set_parent" &
        " already exists, not redeclaring")
when not declared(lv_theme_set_apply_cb):
  proc lv_theme_set_apply_cb*(theme: ptr lv_theme_t_570426887;
                              apply_cb: lv_theme_apply_cb_t_570426885): void {.
      cdecl, importc: "lv_theme_set_apply_cb".}
else:
  static :
    hint("Declaration of " & "lv_theme_set_apply_cb" &
        " already exists, not redeclaring")
when not declared(lv_theme_get_font_small):
  proc lv_theme_get_font_small*(obj: ptr lv_obj_t_570426883): ptr lv_font_t_570426497 {.
      cdecl, importc: "lv_theme_get_font_small".}
else:
  static :
    hint("Declaration of " & "lv_theme_get_font_small" &
        " already exists, not redeclaring")
when not declared(lv_theme_get_font_normal):
  proc lv_theme_get_font_normal*(obj: ptr lv_obj_t_570426883): ptr lv_font_t_570426497 {.
      cdecl, importc: "lv_theme_get_font_normal".}
else:
  static :
    hint("Declaration of " & "lv_theme_get_font_normal" &
        " already exists, not redeclaring")
when not declared(lv_theme_get_font_large):
  proc lv_theme_get_font_large*(obj: ptr lv_obj_t_570426883): ptr lv_font_t_570426497 {.
      cdecl, importc: "lv_theme_get_font_large".}
else:
  static :
    hint("Declaration of " & "lv_theme_get_font_large" &
        " already exists, not redeclaring")
when not declared(lv_theme_get_color_primary):
  proc lv_theme_get_color_primary*(obj: ptr lv_obj_t_570426883): lv_color_t_570426405 {.
      cdecl, importc: "lv_theme_get_color_primary".}
else:
  static :
    hint("Declaration of " & "lv_theme_get_color_primary" &
        " already exists, not redeclaring")
when not declared(lv_theme_get_color_secondary):
  proc lv_theme_get_color_secondary*(obj: ptr lv_obj_t_570426883): lv_color_t_570426405 {.
      cdecl, importc: "lv_theme_get_color_secondary".}
else:
  static :
    hint("Declaration of " & "lv_theme_get_color_secondary" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_scr_act):
  proc lv_disp_get_scr_act*(disp: ptr lv_disp_t_570426761): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_disp_get_scr_act".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_scr_act" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_scr_prev):
  proc lv_disp_get_scr_prev*(disp: ptr lv_disp_t_570426761): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_disp_get_scr_prev".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_scr_prev" &
        " already exists, not redeclaring")
when not declared(lv_disp_load_scr):
  proc lv_disp_load_scr*(scr: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_disp_load_scr".}
else:
  static :
    hint("Declaration of " & "lv_disp_load_scr" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_layer_top):
  proc lv_disp_get_layer_top*(disp: ptr lv_disp_t_570426761): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_disp_get_layer_top".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_layer_top" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_layer_sys):
  proc lv_disp_get_layer_sys*(disp: ptr lv_disp_t_570426761): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_disp_get_layer_sys".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_layer_sys" &
        " already exists, not redeclaring")
when not declared(lv_disp_set_theme):
  proc lv_disp_set_theme*(disp: ptr lv_disp_t_570426761; th: ptr lv_theme_t_570426887): void {.
      cdecl, importc: "lv_disp_set_theme".}
else:
  static :
    hint("Declaration of " & "lv_disp_set_theme" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_theme):
  proc lv_disp_get_theme*(disp: ptr lv_disp_t_570426761): ptr lv_theme_t_570426887 {.
      cdecl, importc: "lv_disp_get_theme".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_theme" &
        " already exists, not redeclaring")
when not declared(lv_disp_set_bg_color):
  proc lv_disp_set_bg_color*(disp: ptr lv_disp_t_570426761; color: lv_color_t_570426405): void {.
      cdecl, importc: "lv_disp_set_bg_color".}
else:
  static :
    hint("Declaration of " & "lv_disp_set_bg_color" &
        " already exists, not redeclaring")
when not declared(lv_disp_set_bg_image):
  proc lv_disp_set_bg_image*(disp: ptr lv_disp_t_570426761; img_src: pointer): void {.
      cdecl, importc: "lv_disp_set_bg_image".}
else:
  static :
    hint("Declaration of " & "lv_disp_set_bg_image" &
        " already exists, not redeclaring")
when not declared(lv_disp_set_bg_opa):
  proc lv_disp_set_bg_opa*(disp: ptr lv_disp_t_570426761; opa: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_disp_set_bg_opa".}
else:
  static :
    hint("Declaration of " & "lv_disp_set_bg_opa" &
        " already exists, not redeclaring")
when not declared(lv_scr_load_anim):
  proc lv_scr_load_anim*(scr: ptr lv_obj_t_570426883;
                         anim_type: lv_scr_load_anim_t_570426891; time: uint32;
                         delay: uint32; auto_del: bool): void {.cdecl,
      importc: "lv_scr_load_anim".}
else:
  static :
    hint("Declaration of " & "lv_scr_load_anim" &
        " already exists, not redeclaring")
when not declared(lv_disp_get_inactive_time):
  proc lv_disp_get_inactive_time*(disp: ptr lv_disp_t_570426761): uint32 {.
      cdecl, importc: "lv_disp_get_inactive_time".}
else:
  static :
    hint("Declaration of " & "lv_disp_get_inactive_time" &
        " already exists, not redeclaring")
when not declared(lv_disp_trig_activity):
  proc lv_disp_trig_activity*(disp: ptr lv_disp_t_570426761): void {.cdecl,
      importc: "lv_disp_trig_activity".}
else:
  static :
    hint("Declaration of " & "lv_disp_trig_activity" &
        " already exists, not redeclaring")
when not declared(lv_disp_clean_dcache):
  proc lv_disp_clean_dcache*(disp: ptr lv_disp_t_570426761): void {.cdecl,
      importc: "lv_disp_clean_dcache".}
else:
  static :
    hint("Declaration of " & "lv_disp_clean_dcache" &
        " already exists, not redeclaring")
when not declared(lv_disp_enable_invalidation):
  proc lv_disp_enable_invalidation*(disp: ptr lv_disp_t_570426761; en: bool): void {.
      cdecl, importc: "lv_disp_enable_invalidation".}
else:
  static :
    hint("Declaration of " & "lv_disp_enable_invalidation" &
        " already exists, not redeclaring")
when not declared(lv_disp_is_invalidation_enabled):
  proc lv_disp_is_invalidation_enabled*(disp: ptr lv_disp_t_570426761): bool {.
      cdecl, importc: "lv_disp_is_invalidation_enabled".}
else:
  static :
    hint("Declaration of " & "lv_disp_is_invalidation_enabled" &
        " already exists, not redeclaring")
when not declared(internal_lv_disp_get_refr_timer):
  proc internal_lv_disp_get_refr_timer*(disp: ptr lv_disp_t_570426761): ptr lv_timer_t_570426419 {.
      cdecl, importc: "_lv_disp_get_refr_timer".}
else:
  static :
    hint("Declaration of " & "internal_lv_disp_get_refr_timer" &
        " already exists, not redeclaring")
when not declared(lv_font_load):
  proc lv_font_load*(fontName: cstring): ptr lv_font_t_570426497 {.cdecl,
      importc: "lv_font_load".}
else:
  static :
    hint("Declaration of " & "lv_font_load" & " already exists, not redeclaring")
when not declared(lv_font_free):
  proc lv_font_free*(font: ptr lv_font_t_570426497): void {.cdecl,
      importc: "lv_font_free".}
else:
  static :
    hint("Declaration of " & "lv_font_free" & " already exists, not redeclaring")
when not declared(lv_font_get_bitmap_fmt_txt):
  proc lv_font_get_bitmap_fmt_txt*(font: ptr lv_font_t_570426497; letter: uint32): ptr uint8 {.
      cdecl, importc: "lv_font_get_bitmap_fmt_txt".}
else:
  static :
    hint("Declaration of " & "lv_font_get_bitmap_fmt_txt" &
        " already exists, not redeclaring")
when not declared(lv_font_get_glyph_dsc_fmt_txt):
  proc lv_font_get_glyph_dsc_fmt_txt*(font: ptr lv_font_t_570426497;
                                      dsc_out: ptr lv_font_glyph_dsc_t_570426493;
                                      unicode_letter: uint32;
                                      unicode_letter_next: uint32): bool {.
      cdecl, importc: "lv_font_get_glyph_dsc_fmt_txt".}
else:
  static :
    hint("Declaration of " & "lv_font_get_glyph_dsc_fmt_txt" &
        " already exists, not redeclaring")
when not declared(internal_lv_font_clean_up_fmt_txt):
  proc internal_lv_font_clean_up_fmt_txt*(): void {.cdecl,
      importc: "_lv_font_clean_up_fmt_txt".}
else:
  static :
    hint("Declaration of " & "internal_lv_font_clean_up_fmt_txt" &
        " already exists, not redeclaring")
when not declared(lv_arc_class):
  var lv_arc_class* {.importc: "lv_arc_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_arc_class" & " already exists, not redeclaring")
when not declared(lv_arc_create):
  proc lv_arc_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_arc_create".}
else:
  static :
    hint("Declaration of " & "lv_arc_create" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_start_angle):
  proc lv_arc_set_start_angle*(obj: ptr lv_obj_t_570426883; start: uint16): void {.
      cdecl, importc: "lv_arc_set_start_angle".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_start_angle" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_end_angle):
  proc lv_arc_set_end_angle*(obj: ptr lv_obj_t_570426883; end_arg: uint16): void {.
      cdecl, importc: "lv_arc_set_end_angle".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_end_angle" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_angles):
  proc lv_arc_set_angles*(obj: ptr lv_obj_t_570426883; start: uint16;
                          end_arg: uint16): void {.cdecl,
      importc: "lv_arc_set_angles".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_angles" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_bg_start_angle):
  proc lv_arc_set_bg_start_angle*(obj: ptr lv_obj_t_570426883; start: uint16): void {.
      cdecl, importc: "lv_arc_set_bg_start_angle".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_bg_start_angle" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_bg_end_angle):
  proc lv_arc_set_bg_end_angle*(obj: ptr lv_obj_t_570426883; end_arg: uint16): void {.
      cdecl, importc: "lv_arc_set_bg_end_angle".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_bg_end_angle" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_bg_angles):
  proc lv_arc_set_bg_angles*(obj: ptr lv_obj_t_570426883; start: uint16;
                             end_arg: uint16): void {.cdecl,
      importc: "lv_arc_set_bg_angles".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_bg_angles" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_rotation):
  proc lv_arc_set_rotation*(obj: ptr lv_obj_t_570426883; rotation: uint16): void {.
      cdecl, importc: "lv_arc_set_rotation".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_rotation" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_mode):
  proc lv_arc_set_mode*(obj: ptr lv_obj_t_570426883; type_arg: lv_arc_mode_t_570426923): void {.
      cdecl, importc: "lv_arc_set_mode".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_mode" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_value):
  proc lv_arc_set_value*(obj: ptr lv_obj_t_570426883; value: int16): void {.
      cdecl, importc: "lv_arc_set_value".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_value" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_range):
  proc lv_arc_set_range*(obj: ptr lv_obj_t_570426883; min: int16; max: int16): void {.
      cdecl, importc: "lv_arc_set_range".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_range" &
        " already exists, not redeclaring")
when not declared(lv_arc_set_change_rate):
  proc lv_arc_set_change_rate*(obj: ptr lv_obj_t_570426883; rate: uint16): void {.
      cdecl, importc: "lv_arc_set_change_rate".}
else:
  static :
    hint("Declaration of " & "lv_arc_set_change_rate" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_angle_start):
  proc lv_arc_get_angle_start*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_arc_get_angle_start".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_angle_start" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_angle_end):
  proc lv_arc_get_angle_end*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_arc_get_angle_end".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_angle_end" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_bg_angle_start):
  proc lv_arc_get_bg_angle_start*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_arc_get_bg_angle_start".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_bg_angle_start" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_bg_angle_end):
  proc lv_arc_get_bg_angle_end*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_arc_get_bg_angle_end".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_bg_angle_end" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_value):
  proc lv_arc_get_value*(obj: ptr lv_obj_t_570426883): int16 {.cdecl,
      importc: "lv_arc_get_value".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_value" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_min_value):
  proc lv_arc_get_min_value*(obj: ptr lv_obj_t_570426883): int16 {.cdecl,
      importc: "lv_arc_get_min_value".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_min_value" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_max_value):
  proc lv_arc_get_max_value*(obj: ptr lv_obj_t_570426883): int16 {.cdecl,
      importc: "lv_arc_get_max_value".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_max_value" &
        " already exists, not redeclaring")
when not declared(lv_arc_get_mode):
  proc lv_arc_get_mode*(obj: ptr lv_obj_t_570426883): lv_arc_mode_t_570426923 {.
      cdecl, importc: "lv_arc_get_mode".}
else:
  static :
    hint("Declaration of " & "lv_arc_get_mode" &
        " already exists, not redeclaring")
when not declared(lv_arc_align_obj_to_angle):
  proc lv_arc_align_obj_to_angle*(obj: ptr lv_obj_t_570426883;
                                  obj_to_align: ptr lv_obj_t_570426883;
                                  r_offset: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_arc_align_obj_to_angle".}
else:
  static :
    hint("Declaration of " & "lv_arc_align_obj_to_angle" &
        " already exists, not redeclaring")
when not declared(lv_arc_rotate_obj_to_angle):
  proc lv_arc_rotate_obj_to_angle*(obj: ptr lv_obj_t_570426883;
                                   obj_to_rotate: ptr lv_obj_t_570426883;
                                   r_offset: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_arc_rotate_obj_to_angle".}
else:
  static :
    hint("Declaration of " & "lv_arc_rotate_obj_to_angle" &
        " already exists, not redeclaring")
when not declared(lv_btn_class):
  var lv_btn_class* {.importc: "lv_btn_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_btn_class" & " already exists, not redeclaring")
when not declared(lv_btn_create):
  proc lv_btn_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_btn_create".}
else:
  static :
    hint("Declaration of " & "lv_btn_create" &
        " already exists, not redeclaring")
when not declared(lv_img_class):
  var lv_img_class* {.importc: "lv_img_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_img_class" & " already exists, not redeclaring")
when not declared(lv_img_create):
  proc lv_img_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_img_create".}
else:
  static :
    hint("Declaration of " & "lv_img_create" &
        " already exists, not redeclaring")
when not declared(lv_img_set_src):
  proc lv_img_set_src*(obj: ptr lv_obj_t_570426883; src: pointer): void {.cdecl,
      importc: "lv_img_set_src".}
else:
  static :
    hint("Declaration of " & "lv_img_set_src" &
        " already exists, not redeclaring")
when not declared(lv_img_set_offset_x):
  proc lv_img_set_offset_x*(obj: ptr lv_obj_t_570426883; x: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_img_set_offset_x".}
else:
  static :
    hint("Declaration of " & "lv_img_set_offset_x" &
        " already exists, not redeclaring")
when not declared(lv_img_set_offset_y):
  proc lv_img_set_offset_y*(obj: ptr lv_obj_t_570426883; y: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_img_set_offset_y".}
else:
  static :
    hint("Declaration of " & "lv_img_set_offset_y" &
        " already exists, not redeclaring")
when not declared(lv_img_set_angle):
  proc lv_img_set_angle*(obj: ptr lv_obj_t_570426883; angle: int16): void {.
      cdecl, importc: "lv_img_set_angle".}
else:
  static :
    hint("Declaration of " & "lv_img_set_angle" &
        " already exists, not redeclaring")
when not declared(lv_img_set_pivot):
  proc lv_img_set_pivot*(obj: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                         y: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_img_set_pivot".}
else:
  static :
    hint("Declaration of " & "lv_img_set_pivot" &
        " already exists, not redeclaring")
when not declared(lv_img_set_zoom):
  proc lv_img_set_zoom*(obj: ptr lv_obj_t_570426883; zoom: uint16): void {.
      cdecl, importc: "lv_img_set_zoom".}
else:
  static :
    hint("Declaration of " & "lv_img_set_zoom" &
        " already exists, not redeclaring")
when not declared(lv_img_set_antialias):
  proc lv_img_set_antialias*(obj: ptr lv_obj_t_570426883; antialias: bool): void {.
      cdecl, importc: "lv_img_set_antialias".}
else:
  static :
    hint("Declaration of " & "lv_img_set_antialias" &
        " already exists, not redeclaring")
when not declared(lv_img_set_size_mode):
  proc lv_img_set_size_mode*(obj: ptr lv_obj_t_570426883;
                             mode: lv_img_size_mode_t_570426941): void {.cdecl,
      importc: "lv_img_set_size_mode".}
else:
  static :
    hint("Declaration of " & "lv_img_set_size_mode" &
        " already exists, not redeclaring")
when not declared(lv_img_get_src):
  proc lv_img_get_src*(obj: ptr lv_obj_t_570426883): pointer {.cdecl,
      importc: "lv_img_get_src".}
else:
  static :
    hint("Declaration of " & "lv_img_get_src" &
        " already exists, not redeclaring")
when not declared(lv_img_get_offset_x):
  proc lv_img_get_offset_x*(obj: ptr lv_obj_t_570426883): lv_coord_t_570426467 {.
      cdecl, importc: "lv_img_get_offset_x".}
else:
  static :
    hint("Declaration of " & "lv_img_get_offset_x" &
        " already exists, not redeclaring")
when not declared(lv_img_get_offset_y):
  proc lv_img_get_offset_y*(obj: ptr lv_obj_t_570426883): lv_coord_t_570426467 {.
      cdecl, importc: "lv_img_get_offset_y".}
else:
  static :
    hint("Declaration of " & "lv_img_get_offset_y" &
        " already exists, not redeclaring")
when not declared(lv_img_get_angle):
  proc lv_img_get_angle*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_img_get_angle".}
else:
  static :
    hint("Declaration of " & "lv_img_get_angle" &
        " already exists, not redeclaring")
when not declared(lv_img_get_pivot):
  proc lv_img_get_pivot*(obj: ptr lv_obj_t_570426883; pivot: ptr lv_point_t_570426471): void {.
      cdecl, importc: "lv_img_get_pivot".}
else:
  static :
    hint("Declaration of " & "lv_img_get_pivot" &
        " already exists, not redeclaring")
when not declared(lv_img_get_zoom):
  proc lv_img_get_zoom*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_img_get_zoom".}
else:
  static :
    hint("Declaration of " & "lv_img_get_zoom" &
        " already exists, not redeclaring")
when not declared(lv_img_get_antialias):
  proc lv_img_get_antialias*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_img_get_antialias".}
else:
  static :
    hint("Declaration of " & "lv_img_get_antialias" &
        " already exists, not redeclaring")
when not declared(lv_img_get_size_mode):
  proc lv_img_get_size_mode*(obj: ptr lv_obj_t_570426883): lv_img_size_mode_t_570426941 {.
      cdecl, importc: "lv_img_get_size_mode".}
else:
  static :
    hint("Declaration of " & "lv_img_get_size_mode" &
        " already exists, not redeclaring")
when not declared(lv_label_class):
  var lv_label_class* {.importc: "lv_label_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_label_class" &
        " already exists, not redeclaring")
when not declared(lv_label_create):
  proc lv_label_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_label_create".}
else:
  static :
    hint("Declaration of " & "lv_label_create" &
        " already exists, not redeclaring")
when not declared(lv_label_set_text):
  proc lv_label_set_text*(obj: ptr lv_obj_t_570426883; text: cstring): void {.
      cdecl, importc: "lv_label_set_text".}
else:
  static :
    hint("Declaration of " & "lv_label_set_text" &
        " already exists, not redeclaring")
when not declared(lv_label_set_text_fmt):
  proc lv_label_set_text_fmt*(obj: ptr lv_obj_t_570426883; fmt: cstring): void {.
      cdecl, varargs, importc: "lv_label_set_text_fmt".}
else:
  static :
    hint("Declaration of " & "lv_label_set_text_fmt" &
        " already exists, not redeclaring")
when not declared(lv_label_set_text_static):
  proc lv_label_set_text_static*(obj: ptr lv_obj_t_570426883; text: cstring): void {.
      cdecl, importc: "lv_label_set_text_static".}
else:
  static :
    hint("Declaration of " & "lv_label_set_text_static" &
        " already exists, not redeclaring")
when not declared(lv_label_set_long_mode):
  proc lv_label_set_long_mode*(obj: ptr lv_obj_t_570426883;
                               long_mode: lv_label_long_mode_t_570426943): void {.
      cdecl, importc: "lv_label_set_long_mode".}
else:
  static :
    hint("Declaration of " & "lv_label_set_long_mode" &
        " already exists, not redeclaring")
when not declared(lv_label_set_recolor):
  proc lv_label_set_recolor*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_label_set_recolor".}
else:
  static :
    hint("Declaration of " & "lv_label_set_recolor" &
        " already exists, not redeclaring")
when not declared(lv_label_set_text_sel_start):
  proc lv_label_set_text_sel_start*(obj: ptr lv_obj_t_570426883; index: uint32): void {.
      cdecl, importc: "lv_label_set_text_sel_start".}
else:
  static :
    hint("Declaration of " & "lv_label_set_text_sel_start" &
        " already exists, not redeclaring")
when not declared(lv_label_set_text_sel_end):
  proc lv_label_set_text_sel_end*(obj: ptr lv_obj_t_570426883; index: uint32): void {.
      cdecl, importc: "lv_label_set_text_sel_end".}
else:
  static :
    hint("Declaration of " & "lv_label_set_text_sel_end" &
        " already exists, not redeclaring")
when not declared(lv_label_get_text):
  proc lv_label_get_text*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_label_get_text".}
else:
  static :
    hint("Declaration of " & "lv_label_get_text" &
        " already exists, not redeclaring")
when not declared(lv_label_get_long_mode):
  proc lv_label_get_long_mode*(obj: ptr lv_obj_t_570426883): lv_label_long_mode_t_570426943 {.
      cdecl, importc: "lv_label_get_long_mode".}
else:
  static :
    hint("Declaration of " & "lv_label_get_long_mode" &
        " already exists, not redeclaring")
when not declared(lv_label_get_recolor):
  proc lv_label_get_recolor*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_label_get_recolor".}
else:
  static :
    hint("Declaration of " & "lv_label_get_recolor" &
        " already exists, not redeclaring")
when not declared(lv_label_get_letter_pos):
  proc lv_label_get_letter_pos*(obj: ptr lv_obj_t_570426883; char_id: uint32;
                                pos: ptr lv_point_t_570426471): void {.cdecl,
      importc: "lv_label_get_letter_pos".}
else:
  static :
    hint("Declaration of " & "lv_label_get_letter_pos" &
        " already exists, not redeclaring")
when not declared(lv_label_get_letter_on):
  proc lv_label_get_letter_on*(obj: ptr lv_obj_t_570426883;
                               pos_in: ptr lv_point_t_570426471): uint32 {.
      cdecl, importc: "lv_label_get_letter_on".}
else:
  static :
    hint("Declaration of " & "lv_label_get_letter_on" &
        " already exists, not redeclaring")
when not declared(lv_label_is_char_under_pos):
  proc lv_label_is_char_under_pos*(obj: ptr lv_obj_t_570426883;
                                   pos: ptr lv_point_t_570426471): bool {.cdecl,
      importc: "lv_label_is_char_under_pos".}
else:
  static :
    hint("Declaration of " & "lv_label_is_char_under_pos" &
        " already exists, not redeclaring")
when not declared(lv_label_get_text_selection_start):
  proc lv_label_get_text_selection_start*(obj: ptr lv_obj_t_570426883): uint32 {.
      cdecl, importc: "lv_label_get_text_selection_start".}
else:
  static :
    hint("Declaration of " & "lv_label_get_text_selection_start" &
        " already exists, not redeclaring")
when not declared(lv_label_get_text_selection_end):
  proc lv_label_get_text_selection_end*(obj: ptr lv_obj_t_570426883): uint32 {.
      cdecl, importc: "lv_label_get_text_selection_end".}
else:
  static :
    hint("Declaration of " & "lv_label_get_text_selection_end" &
        " already exists, not redeclaring")
when not declared(lv_label_ins_text):
  proc lv_label_ins_text*(obj: ptr lv_obj_t_570426883; pos: uint32; txt: cstring): void {.
      cdecl, importc: "lv_label_ins_text".}
else:
  static :
    hint("Declaration of " & "lv_label_ins_text" &
        " already exists, not redeclaring")
when not declared(lv_label_cut_text):
  proc lv_label_cut_text*(obj: ptr lv_obj_t_570426883; pos: uint32; cnt: uint32): void {.
      cdecl, importc: "lv_label_cut_text".}
else:
  static :
    hint("Declaration of " & "lv_label_cut_text" &
        " already exists, not redeclaring")
when not declared(lv_line_class):
  var lv_line_class* {.importc: "lv_line_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_line_class" &
        " already exists, not redeclaring")
when not declared(lv_line_create):
  proc lv_line_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_line_create".}
else:
  static :
    hint("Declaration of " & "lv_line_create" &
        " already exists, not redeclaring")
when not declared(lv_line_set_points):
  proc lv_line_set_points*(obj: ptr lv_obj_t_570426883;
                           points: ptr UncheckedArray[lv_point_t_570426471];
                           point_num: uint16): void {.cdecl,
      importc: "lv_line_set_points".}
else:
  static :
    hint("Declaration of " & "lv_line_set_points" &
        " already exists, not redeclaring")
when not declared(lv_line_set_y_invert):
  proc lv_line_set_y_invert*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_line_set_y_invert".}
else:
  static :
    hint("Declaration of " & "lv_line_set_y_invert" &
        " already exists, not redeclaring")
when not declared(lv_line_get_y_invert):
  proc lv_line_get_y_invert*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_line_get_y_invert".}
else:
  static :
    hint("Declaration of " & "lv_line_get_y_invert" &
        " already exists, not redeclaring")
when not declared(lv_table_class):
  var lv_table_class* {.importc: "lv_table_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_table_class" &
        " already exists, not redeclaring")
when not declared(lv_table_create):
  proc lv_table_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_table_create".}
else:
  static :
    hint("Declaration of " & "lv_table_create" &
        " already exists, not redeclaring")
when not declared(lv_table_set_cell_value):
  proc lv_table_set_cell_value*(obj: ptr lv_obj_t_570426883; row: uint16;
                                col: uint16; txt: cstring): void {.cdecl,
      importc: "lv_table_set_cell_value".}
else:
  static :
    hint("Declaration of " & "lv_table_set_cell_value" &
        " already exists, not redeclaring")
when not declared(lv_table_set_cell_value_fmt):
  proc lv_table_set_cell_value_fmt*(obj: ptr lv_obj_t_570426883; row: uint16;
                                    col: uint16; fmt: cstring): void {.cdecl,
      varargs, importc: "lv_table_set_cell_value_fmt".}
else:
  static :
    hint("Declaration of " & "lv_table_set_cell_value_fmt" &
        " already exists, not redeclaring")
when not declared(lv_table_set_row_cnt):
  proc lv_table_set_row_cnt*(obj: ptr lv_obj_t_570426883; row_cnt: uint16): void {.
      cdecl, importc: "lv_table_set_row_cnt".}
else:
  static :
    hint("Declaration of " & "lv_table_set_row_cnt" &
        " already exists, not redeclaring")
when not declared(lv_table_set_col_cnt):
  proc lv_table_set_col_cnt*(obj: ptr lv_obj_t_570426883; col_cnt: uint16): void {.
      cdecl, importc: "lv_table_set_col_cnt".}
else:
  static :
    hint("Declaration of " & "lv_table_set_col_cnt" &
        " already exists, not redeclaring")
when not declared(lv_table_set_col_width):
  proc lv_table_set_col_width*(obj: ptr lv_obj_t_570426883; col_id: uint16;
                               w: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_table_set_col_width".}
else:
  static :
    hint("Declaration of " & "lv_table_set_col_width" &
        " already exists, not redeclaring")
when not declared(lv_table_add_cell_ctrl):
  proc lv_table_add_cell_ctrl*(obj: ptr lv_obj_t_570426883; row: uint16;
                               col: uint16; ctrl: lv_table_cell_ctrl_t_570426953): void {.
      cdecl, importc: "lv_table_add_cell_ctrl".}
else:
  static :
    hint("Declaration of " & "lv_table_add_cell_ctrl" &
        " already exists, not redeclaring")
when not declared(lv_table_clear_cell_ctrl):
  proc lv_table_clear_cell_ctrl*(obj: ptr lv_obj_t_570426883; row: uint16;
                                 col: uint16; ctrl: lv_table_cell_ctrl_t_570426953): void {.
      cdecl, importc: "lv_table_clear_cell_ctrl".}
else:
  static :
    hint("Declaration of " & "lv_table_clear_cell_ctrl" &
        " already exists, not redeclaring")
when not declared(lv_table_set_cell_user_data):
  proc lv_table_set_cell_user_data*(obj: ptr lv_obj_t_570426883; row: uint16;
                                    col: uint16; user_data: pointer): void {.
      cdecl, importc: "lv_table_set_cell_user_data".}
else:
  static :
    hint("Declaration of " & "lv_table_set_cell_user_data" &
        " already exists, not redeclaring")
when not declared(lv_table_get_cell_value):
  proc lv_table_get_cell_value*(obj: ptr lv_obj_t_570426883; row: uint16;
                                col: uint16): cstring {.cdecl,
      importc: "lv_table_get_cell_value".}
else:
  static :
    hint("Declaration of " & "lv_table_get_cell_value" &
        " already exists, not redeclaring")
when not declared(lv_table_get_row_cnt):
  proc lv_table_get_row_cnt*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_table_get_row_cnt".}
else:
  static :
    hint("Declaration of " & "lv_table_get_row_cnt" &
        " already exists, not redeclaring")
when not declared(lv_table_get_col_cnt):
  proc lv_table_get_col_cnt*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_table_get_col_cnt".}
else:
  static :
    hint("Declaration of " & "lv_table_get_col_cnt" &
        " already exists, not redeclaring")
when not declared(lv_table_get_col_width):
  proc lv_table_get_col_width*(obj: ptr lv_obj_t_570426883; col: uint16): lv_coord_t_570426467 {.
      cdecl, importc: "lv_table_get_col_width".}
else:
  static :
    hint("Declaration of " & "lv_table_get_col_width" &
        " already exists, not redeclaring")
when not declared(lv_table_has_cell_ctrl):
  proc lv_table_has_cell_ctrl*(obj: ptr lv_obj_t_570426883; row: uint16;
                               col: uint16; ctrl: lv_table_cell_ctrl_t_570426953): bool {.
      cdecl, importc: "lv_table_has_cell_ctrl".}
else:
  static :
    hint("Declaration of " & "lv_table_has_cell_ctrl" &
        " already exists, not redeclaring")
when not declared(lv_table_get_selected_cell):
  proc lv_table_get_selected_cell*(obj: ptr lv_obj_t_570426883; row: ptr uint16;
                                   col: ptr uint16): void {.cdecl,
      importc: "lv_table_get_selected_cell".}
else:
  static :
    hint("Declaration of " & "lv_table_get_selected_cell" &
        " already exists, not redeclaring")
when not declared(lv_table_get_cell_user_data):
  proc lv_table_get_cell_user_data*(obj: ptr lv_obj_t_570426883; row: uint16;
                                    col: uint16): pointer {.cdecl,
      importc: "lv_table_get_cell_user_data".}
else:
  static :
    hint("Declaration of " & "lv_table_get_cell_user_data" &
        " already exists, not redeclaring")
when not declared(lv_checkbox_class):
  var lv_checkbox_class* {.importc: "lv_checkbox_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_checkbox_class" &
        " already exists, not redeclaring")
when not declared(lv_checkbox_create):
  proc lv_checkbox_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_checkbox_create".}
else:
  static :
    hint("Declaration of " & "lv_checkbox_create" &
        " already exists, not redeclaring")
when not declared(lv_checkbox_set_text):
  proc lv_checkbox_set_text*(obj: ptr lv_obj_t_570426883; txt: cstring): void {.
      cdecl, importc: "lv_checkbox_set_text".}
else:
  static :
    hint("Declaration of " & "lv_checkbox_set_text" &
        " already exists, not redeclaring")
when not declared(lv_checkbox_set_text_static):
  proc lv_checkbox_set_text_static*(obj: ptr lv_obj_t_570426883; txt: cstring): void {.
      cdecl, importc: "lv_checkbox_set_text_static".}
else:
  static :
    hint("Declaration of " & "lv_checkbox_set_text_static" &
        " already exists, not redeclaring")
when not declared(lv_checkbox_get_text):
  proc lv_checkbox_get_text*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_checkbox_get_text".}
else:
  static :
    hint("Declaration of " & "lv_checkbox_get_text" &
        " already exists, not redeclaring")
when not declared(lv_bar_class):
  var lv_bar_class* {.importc: "lv_bar_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_bar_class" & " already exists, not redeclaring")
when not declared(lv_bar_create):
  proc lv_bar_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_bar_create".}
else:
  static :
    hint("Declaration of " & "lv_bar_create" &
        " already exists, not redeclaring")
when not declared(lv_bar_set_value):
  proc lv_bar_set_value*(obj: ptr lv_obj_t_570426883; value: int32;
                         anim: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_bar_set_value".}
else:
  static :
    hint("Declaration of " & "lv_bar_set_value" &
        " already exists, not redeclaring")
when not declared(lv_bar_set_start_value):
  proc lv_bar_set_start_value*(obj: ptr lv_obj_t_570426883; start_value: int32;
                               anim: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_bar_set_start_value".}
else:
  static :
    hint("Declaration of " & "lv_bar_set_start_value" &
        " already exists, not redeclaring")
when not declared(lv_bar_set_range):
  proc lv_bar_set_range*(obj: ptr lv_obj_t_570426883; min: int32; max: int32): void {.
      cdecl, importc: "lv_bar_set_range".}
else:
  static :
    hint("Declaration of " & "lv_bar_set_range" &
        " already exists, not redeclaring")
when not declared(lv_bar_set_mode):
  proc lv_bar_set_mode*(obj: ptr lv_obj_t_570426883; mode: lv_bar_mode_t_570426975): void {.
      cdecl, importc: "lv_bar_set_mode".}
else:
  static :
    hint("Declaration of " & "lv_bar_set_mode" &
        " already exists, not redeclaring")
when not declared(lv_bar_get_value):
  proc lv_bar_get_value*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_bar_get_value".}
else:
  static :
    hint("Declaration of " & "lv_bar_get_value" &
        " already exists, not redeclaring")
when not declared(lv_bar_get_start_value):
  proc lv_bar_get_start_value*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_bar_get_start_value".}
else:
  static :
    hint("Declaration of " & "lv_bar_get_start_value" &
        " already exists, not redeclaring")
when not declared(lv_bar_get_min_value):
  proc lv_bar_get_min_value*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_bar_get_min_value".}
else:
  static :
    hint("Declaration of " & "lv_bar_get_min_value" &
        " already exists, not redeclaring")
when not declared(lv_bar_get_max_value):
  proc lv_bar_get_max_value*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_bar_get_max_value".}
else:
  static :
    hint("Declaration of " & "lv_bar_get_max_value" &
        " already exists, not redeclaring")
when not declared(lv_bar_get_mode):
  proc lv_bar_get_mode*(obj: ptr lv_obj_t_570426883): lv_bar_mode_t_570426975 {.
      cdecl, importc: "lv_bar_get_mode".}
else:
  static :
    hint("Declaration of " & "lv_bar_get_mode" &
        " already exists, not redeclaring")
when not declared(lv_slider_class):
  var lv_slider_class* {.importc: "lv_slider_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_slider_class" &
        " already exists, not redeclaring")
when not declared(lv_slider_create):
  proc lv_slider_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_slider_create".}
else:
  static :
    hint("Declaration of " & "lv_slider_create" &
        " already exists, not redeclaring")
when not declared(lv_slider_is_dragged):
  proc lv_slider_is_dragged*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_slider_is_dragged".}
else:
  static :
    hint("Declaration of " & "lv_slider_is_dragged" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_class):
  var lv_btnmatrix_class* {.importc: "lv_btnmatrix_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_class" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_create):
  proc lv_btnmatrix_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_btnmatrix_create".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_create" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_map):
  proc lv_btnmatrix_set_map*(obj: ptr lv_obj_t_570426883;
                             map: ptr UncheckedArray[cstring]): void {.cdecl,
      importc: "lv_btnmatrix_set_map".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_map" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_ctrl_map):
  proc lv_btnmatrix_set_ctrl_map*(obj: ptr lv_obj_t_570426883; ctrl_map: ptr UncheckedArray[
      lv_btnmatrix_ctrl_t_570426999]): void {.cdecl,
      importc: "lv_btnmatrix_set_ctrl_map".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_ctrl_map" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_selected_btn):
  proc lv_btnmatrix_set_selected_btn*(obj: ptr lv_obj_t_570426883;
                                      btn_id: uint16): void {.cdecl,
      importc: "lv_btnmatrix_set_selected_btn".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_selected_btn" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_btn_ctrl):
  proc lv_btnmatrix_set_btn_ctrl*(obj: ptr lv_obj_t_570426883; btn_id: uint16;
                                  ctrl: lv_btnmatrix_ctrl_t_570426999): void {.
      cdecl, importc: "lv_btnmatrix_set_btn_ctrl".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_btn_ctrl" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_clear_btn_ctrl):
  proc lv_btnmatrix_clear_btn_ctrl*(obj: ptr lv_obj_t_570426883; btn_id: uint16;
                                    ctrl: lv_btnmatrix_ctrl_t_570426999): void {.
      cdecl, importc: "lv_btnmatrix_clear_btn_ctrl".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_clear_btn_ctrl" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_btn_ctrl_all):
  proc lv_btnmatrix_set_btn_ctrl_all*(obj: ptr lv_obj_t_570426883;
                                      ctrl: lv_btnmatrix_ctrl_t_570426999): void {.
      cdecl, importc: "lv_btnmatrix_set_btn_ctrl_all".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_btn_ctrl_all" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_clear_btn_ctrl_all):
  proc lv_btnmatrix_clear_btn_ctrl_all*(obj: ptr lv_obj_t_570426883;
                                        ctrl: lv_btnmatrix_ctrl_t_570426999): void {.
      cdecl, importc: "lv_btnmatrix_clear_btn_ctrl_all".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_clear_btn_ctrl_all" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_btn_width):
  proc lv_btnmatrix_set_btn_width*(obj: ptr lv_obj_t_570426883; btn_id: uint16;
                                   width: uint8): void {.cdecl,
      importc: "lv_btnmatrix_set_btn_width".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_btn_width" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_set_one_checked):
  proc lv_btnmatrix_set_one_checked*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_btnmatrix_set_one_checked".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_set_one_checked" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_get_map):
  proc lv_btnmatrix_get_map*(obj: ptr lv_obj_t_570426883): ptr cstring {.cdecl,
      importc: "lv_btnmatrix_get_map".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_get_map" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_get_selected_btn):
  proc lv_btnmatrix_get_selected_btn*(obj: ptr lv_obj_t_570426883): uint16 {.
      cdecl, importc: "lv_btnmatrix_get_selected_btn".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_get_selected_btn" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_get_btn_text):
  proc lv_btnmatrix_get_btn_text*(obj: ptr lv_obj_t_570426883; btn_id: uint16): cstring {.
      cdecl, importc: "lv_btnmatrix_get_btn_text".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_get_btn_text" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_has_btn_ctrl):
  proc lv_btnmatrix_has_btn_ctrl*(obj: ptr lv_obj_t_570426883; btn_id: uint16;
                                  ctrl: lv_btnmatrix_ctrl_t_570426999): bool {.
      cdecl, importc: "lv_btnmatrix_has_btn_ctrl".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_has_btn_ctrl" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_get_one_checked):
  proc lv_btnmatrix_get_one_checked*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_btnmatrix_get_one_checked".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_get_one_checked" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_class):
  var lv_dropdown_class* {.importc: "lv_dropdown_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_dropdown_class" &
        " already exists, not redeclaring")
when not declared(lv_dropdownlist_class):
  var lv_dropdownlist_class* {.importc: "lv_dropdownlist_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_dropdownlist_class" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_create):
  proc lv_dropdown_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_dropdown_create".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_create" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_text):
  proc lv_dropdown_set_text*(obj: ptr lv_obj_t_570426883; txt: cstring): void {.
      cdecl, importc: "lv_dropdown_set_text".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_text" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_options):
  proc lv_dropdown_set_options*(obj: ptr lv_obj_t_570426883; options: cstring): void {.
      cdecl, importc: "lv_dropdown_set_options".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_options" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_options_static):
  proc lv_dropdown_set_options_static*(obj: ptr lv_obj_t_570426883;
                                       options: cstring): void {.cdecl,
      importc: "lv_dropdown_set_options_static".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_options_static" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_add_option):
  proc lv_dropdown_add_option*(obj: ptr lv_obj_t_570426883; option: cstring;
                               pos: uint32): void {.cdecl,
      importc: "lv_dropdown_add_option".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_add_option" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_clear_options):
  proc lv_dropdown_clear_options*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_dropdown_clear_options".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_clear_options" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_selected):
  proc lv_dropdown_set_selected*(obj: ptr lv_obj_t_570426883; sel_opt: uint16): void {.
      cdecl, importc: "lv_dropdown_set_selected".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_selected" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_dir):
  proc lv_dropdown_set_dir*(obj: ptr lv_obj_t_570426883; dir: lv_dir_t_570426479): void {.
      cdecl, importc: "lv_dropdown_set_dir".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_dir" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_symbol):
  proc lv_dropdown_set_symbol*(obj: ptr lv_obj_t_570426883; symbol: pointer): void {.
      cdecl, importc: "lv_dropdown_set_symbol".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_symbol" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_set_selected_highlight):
  proc lv_dropdown_set_selected_highlight*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_dropdown_set_selected_highlight".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_set_selected_highlight" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_list):
  proc lv_dropdown_get_list*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_dropdown_get_list".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_list" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_text):
  proc lv_dropdown_get_text*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_dropdown_get_text".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_text" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_options):
  proc lv_dropdown_get_options*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_dropdown_get_options".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_options" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_selected):
  proc lv_dropdown_get_selected*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_dropdown_get_selected".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_selected" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_option_cnt):
  proc lv_dropdown_get_option_cnt*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_dropdown_get_option_cnt".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_option_cnt" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_selected_str):
  proc lv_dropdown_get_selected_str*(obj: ptr lv_obj_t_570426883; buf: cstring;
                                     buf_size: uint32): void {.cdecl,
      importc: "lv_dropdown_get_selected_str".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_selected_str" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_option_index):
  proc lv_dropdown_get_option_index*(obj: ptr lv_obj_t_570426883;
                                     option: cstring): int32 {.cdecl,
      importc: "lv_dropdown_get_option_index".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_option_index" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_symbol):
  proc lv_dropdown_get_symbol*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_dropdown_get_symbol".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_symbol" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_selected_highlight):
  proc lv_dropdown_get_selected_highlight*(obj: ptr lv_obj_t_570426883): bool {.
      cdecl, importc: "lv_dropdown_get_selected_highlight".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_selected_highlight" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_get_dir):
  proc lv_dropdown_get_dir*(obj: ptr lv_obj_t_570426883): lv_dir_t_570426479 {.
      cdecl, importc: "lv_dropdown_get_dir".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_get_dir" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_open):
  proc lv_dropdown_open*(dropdown_obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_dropdown_open".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_open" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_close):
  proc lv_dropdown_close*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_dropdown_close".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_close" &
        " already exists, not redeclaring")
when not declared(lv_dropdown_is_open):
  proc lv_dropdown_is_open*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_dropdown_is_open".}
else:
  static :
    hint("Declaration of " & "lv_dropdown_is_open" &
        " already exists, not redeclaring")
when not declared(lv_roller_class):
  var lv_roller_class* {.importc: "lv_roller_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_roller_class" &
        " already exists, not redeclaring")
when not declared(lv_roller_create):
  proc lv_roller_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_roller_create".}
else:
  static :
    hint("Declaration of " & "lv_roller_create" &
        " already exists, not redeclaring")
when not declared(lv_roller_set_options):
  proc lv_roller_set_options*(obj: ptr lv_obj_t_570426883; options: cstring;
                              mode: lv_roller_mode_t_570427019): void {.cdecl,
      importc: "lv_roller_set_options".}
else:
  static :
    hint("Declaration of " & "lv_roller_set_options" &
        " already exists, not redeclaring")
when not declared(lv_roller_set_selected):
  proc lv_roller_set_selected*(obj: ptr lv_obj_t_570426883; sel_opt: uint16;
                               anim: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_roller_set_selected".}
else:
  static :
    hint("Declaration of " & "lv_roller_set_selected" &
        " already exists, not redeclaring")
when not declared(lv_roller_set_visible_row_count):
  proc lv_roller_set_visible_row_count*(obj: ptr lv_obj_t_570426883;
                                        row_cnt: uint8): void {.cdecl,
      importc: "lv_roller_set_visible_row_count".}
else:
  static :
    hint("Declaration of " & "lv_roller_set_visible_row_count" &
        " already exists, not redeclaring")
when not declared(lv_roller_get_selected):
  proc lv_roller_get_selected*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_roller_get_selected".}
else:
  static :
    hint("Declaration of " & "lv_roller_get_selected" &
        " already exists, not redeclaring")
when not declared(lv_roller_get_selected_str):
  proc lv_roller_get_selected_str*(obj: ptr lv_obj_t_570426883; buf: cstring;
                                   buf_size: uint32): void {.cdecl,
      importc: "lv_roller_get_selected_str".}
else:
  static :
    hint("Declaration of " & "lv_roller_get_selected_str" &
        " already exists, not redeclaring")
when not declared(lv_roller_get_options):
  proc lv_roller_get_options*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_roller_get_options".}
else:
  static :
    hint("Declaration of " & "lv_roller_get_options" &
        " already exists, not redeclaring")
when not declared(lv_roller_get_option_cnt):
  proc lv_roller_get_option_cnt*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_roller_get_option_cnt".}
else:
  static :
    hint("Declaration of " & "lv_roller_get_option_cnt" &
        " already exists, not redeclaring")
when not declared(lv_textarea_class):
  var lv_textarea_class* {.importc: "lv_textarea_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_textarea_class" &
        " already exists, not redeclaring")
when not declared(lv_textarea_create):
  proc lv_textarea_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_textarea_create".}
else:
  static :
    hint("Declaration of " & "lv_textarea_create" &
        " already exists, not redeclaring")
when not declared(lv_textarea_add_char):
  proc lv_textarea_add_char*(obj: ptr lv_obj_t_570426883; c: uint32): void {.
      cdecl, importc: "lv_textarea_add_char".}
else:
  static :
    hint("Declaration of " & "lv_textarea_add_char" &
        " already exists, not redeclaring")
when not declared(lv_textarea_add_text):
  proc lv_textarea_add_text*(obj: ptr lv_obj_t_570426883; txt: cstring): void {.
      cdecl, importc: "lv_textarea_add_text".}
else:
  static :
    hint("Declaration of " & "lv_textarea_add_text" &
        " already exists, not redeclaring")
when not declared(lv_textarea_del_char):
  proc lv_textarea_del_char*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_del_char".}
else:
  static :
    hint("Declaration of " & "lv_textarea_del_char" &
        " already exists, not redeclaring")
when not declared(lv_textarea_del_char_forward):
  proc lv_textarea_del_char_forward*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_del_char_forward".}
else:
  static :
    hint("Declaration of " & "lv_textarea_del_char_forward" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_text):
  proc lv_textarea_set_text*(obj: ptr lv_obj_t_570426883; txt: cstring): void {.
      cdecl, importc: "lv_textarea_set_text".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_text" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_placeholder_text):
  proc lv_textarea_set_placeholder_text*(obj: ptr lv_obj_t_570426883;
      txt: cstring): void {.cdecl, importc: "lv_textarea_set_placeholder_text".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_placeholder_text" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_cursor_pos):
  proc lv_textarea_set_cursor_pos*(obj: ptr lv_obj_t_570426883; pos: int32): void {.
      cdecl, importc: "lv_textarea_set_cursor_pos".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_cursor_pos" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_cursor_click_pos):
  proc lv_textarea_set_cursor_click_pos*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_textarea_set_cursor_click_pos".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_cursor_click_pos" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_password_mode):
  proc lv_textarea_set_password_mode*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_textarea_set_password_mode".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_password_mode" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_password_bullet):
  proc lv_textarea_set_password_bullet*(obj: ptr lv_obj_t_570426883;
                                        bullet: cstring): void {.cdecl,
      importc: "lv_textarea_set_password_bullet".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_password_bullet" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_one_line):
  proc lv_textarea_set_one_line*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_textarea_set_one_line".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_one_line" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_accepted_chars):
  proc lv_textarea_set_accepted_chars*(obj: ptr lv_obj_t_570426883;
                                       list: cstring): void {.cdecl,
      importc: "lv_textarea_set_accepted_chars".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_accepted_chars" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_max_length):
  proc lv_textarea_set_max_length*(obj: ptr lv_obj_t_570426883; num: uint32): void {.
      cdecl, importc: "lv_textarea_set_max_length".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_max_length" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_insert_replace):
  proc lv_textarea_set_insert_replace*(obj: ptr lv_obj_t_570426883; txt: cstring): void {.
      cdecl, importc: "lv_textarea_set_insert_replace".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_insert_replace" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_text_selection):
  proc lv_textarea_set_text_selection*(obj: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_textarea_set_text_selection".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_text_selection" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_password_show_time):
  proc lv_textarea_set_password_show_time*(obj: ptr lv_obj_t_570426883;
      time: uint16): void {.cdecl, importc: "lv_textarea_set_password_show_time".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_password_show_time" &
        " already exists, not redeclaring")
when not declared(lv_textarea_set_align):
  proc lv_textarea_set_align*(obj: ptr lv_obj_t_570426883;
                              align: lv_text_align_t_570426537): void {.cdecl,
      importc: "lv_textarea_set_align".}
else:
  static :
    hint("Declaration of " & "lv_textarea_set_align" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_text):
  proc lv_textarea_get_text*(obj: ptr lv_obj_t_570426883): cstring {.cdecl,
      importc: "lv_textarea_get_text".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_text" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_placeholder_text):
  proc lv_textarea_get_placeholder_text*(obj: ptr lv_obj_t_570426883): cstring {.
      cdecl, importc: "lv_textarea_get_placeholder_text".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_placeholder_text" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_label):
  proc lv_textarea_get_label*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_textarea_get_label".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_label" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_cursor_pos):
  proc lv_textarea_get_cursor_pos*(obj: ptr lv_obj_t_570426883): uint32 {.cdecl,
      importc: "lv_textarea_get_cursor_pos".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_cursor_pos" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_cursor_click_pos):
  proc lv_textarea_get_cursor_click_pos*(obj: ptr lv_obj_t_570426883): bool {.
      cdecl, importc: "lv_textarea_get_cursor_click_pos".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_cursor_click_pos" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_password_mode):
  proc lv_textarea_get_password_mode*(obj: ptr lv_obj_t_570426883): bool {.
      cdecl, importc: "lv_textarea_get_password_mode".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_password_mode" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_password_bullet):
  proc lv_textarea_get_password_bullet*(obj: ptr lv_obj_t_570426883): cstring {.
      cdecl, importc: "lv_textarea_get_password_bullet".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_password_bullet" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_one_line):
  proc lv_textarea_get_one_line*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_textarea_get_one_line".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_one_line" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_accepted_chars):
  proc lv_textarea_get_accepted_chars*(obj: ptr lv_obj_t_570426883): cstring {.
      cdecl, importc: "lv_textarea_get_accepted_chars".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_accepted_chars" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_max_length):
  proc lv_textarea_get_max_length*(obj: ptr lv_obj_t_570426883): uint32 {.cdecl,
      importc: "lv_textarea_get_max_length".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_max_length" &
        " already exists, not redeclaring")
when not declared(lv_textarea_text_is_selected):
  proc lv_textarea_text_is_selected*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_textarea_text_is_selected".}
else:
  static :
    hint("Declaration of " & "lv_textarea_text_is_selected" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_text_selection):
  proc lv_textarea_get_text_selection*(obj: ptr lv_obj_t_570426883): bool {.
      cdecl, importc: "lv_textarea_get_text_selection".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_text_selection" &
        " already exists, not redeclaring")
when not declared(lv_textarea_get_password_show_time):
  proc lv_textarea_get_password_show_time*(obj: ptr lv_obj_t_570426883): uint16 {.
      cdecl, importc: "lv_textarea_get_password_show_time".}
else:
  static :
    hint("Declaration of " & "lv_textarea_get_password_show_time" &
        " already exists, not redeclaring")
when not declared(lv_textarea_clear_selection):
  proc lv_textarea_clear_selection*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_clear_selection".}
else:
  static :
    hint("Declaration of " & "lv_textarea_clear_selection" &
        " already exists, not redeclaring")
when not declared(lv_textarea_cursor_right):
  proc lv_textarea_cursor_right*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_cursor_right".}
else:
  static :
    hint("Declaration of " & "lv_textarea_cursor_right" &
        " already exists, not redeclaring")
when not declared(lv_textarea_cursor_left):
  proc lv_textarea_cursor_left*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_cursor_left".}
else:
  static :
    hint("Declaration of " & "lv_textarea_cursor_left" &
        " already exists, not redeclaring")
when not declared(lv_textarea_cursor_down):
  proc lv_textarea_cursor_down*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_cursor_down".}
else:
  static :
    hint("Declaration of " & "lv_textarea_cursor_down" &
        " already exists, not redeclaring")
when not declared(lv_textarea_cursor_up):
  proc lv_textarea_cursor_up*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_textarea_cursor_up".}
else:
  static :
    hint("Declaration of " & "lv_textarea_cursor_up" &
        " already exists, not redeclaring")
when not declared(lv_canvas_class):
  var lv_canvas_class* {.importc: "lv_canvas_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_canvas_class" &
        " already exists, not redeclaring")
when not declared(lv_canvas_create):
  proc lv_canvas_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_canvas_create".}
else:
  static :
    hint("Declaration of " & "lv_canvas_create" &
        " already exists, not redeclaring")
when not declared(lv_canvas_set_buffer):
  proc lv_canvas_set_buffer*(canvas: ptr lv_obj_t_570426883; buf: pointer;
                             w: lv_coord_t_570426467; h: lv_coord_t_570426467;
                             cf: lv_img_cf_t_570426581): void {.cdecl,
      importc: "lv_canvas_set_buffer".}
else:
  static :
    hint("Declaration of " & "lv_canvas_set_buffer" &
        " already exists, not redeclaring")
when not declared(lv_canvas_set_px_color):
  proc lv_canvas_set_px_color*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                               y: lv_coord_t_570426467; c: lv_color_t_570426405): void {.
      cdecl, importc: "lv_canvas_set_px_color".}
else:
  static :
    hint("Declaration of " & "lv_canvas_set_px_color" &
        " already exists, not redeclaring")
when not declared(lv_canvas_set_px_opa):
  proc lv_canvas_set_px_opa*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                             y: lv_coord_t_570426467; opa: lv_opa_t_570426521): void {.
      cdecl, importc: "lv_canvas_set_px_opa".}
else:
  static :
    hint("Declaration of " & "lv_canvas_set_px_opa" &
        " already exists, not redeclaring")
when not declared(lv_canvas_set_palette):
  proc lv_canvas_set_palette*(canvas: ptr lv_obj_t_570426883; id: uint8;
                              c: lv_color_t_570426405): void {.cdecl,
      importc: "lv_canvas_set_palette".}
else:
  static :
    hint("Declaration of " & "lv_canvas_set_palette" &
        " already exists, not redeclaring")
when not declared(lv_canvas_get_px):
  proc lv_canvas_get_px*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                         y: lv_coord_t_570426467): lv_color_t_570426405 {.cdecl,
      importc: "lv_canvas_get_px".}
else:
  static :
    hint("Declaration of " & "lv_canvas_get_px" &
        " already exists, not redeclaring")
when not declared(lv_canvas_get_img):
  proc lv_canvas_get_img*(canvas: ptr lv_obj_t_570426883): ptr lv_img_dsc_t_570426589 {.
      cdecl, importc: "lv_canvas_get_img".}
else:
  static :
    hint("Declaration of " & "lv_canvas_get_img" &
        " already exists, not redeclaring")
when not declared(lv_canvas_copy_buf):
  proc lv_canvas_copy_buf*(canvas: ptr lv_obj_t_570426883; to_copy: pointer;
                           x: lv_coord_t_570426467; y: lv_coord_t_570426467;
                           w: lv_coord_t_570426467; h: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_canvas_copy_buf".}
else:
  static :
    hint("Declaration of " & "lv_canvas_copy_buf" &
        " already exists, not redeclaring")
when not declared(lv_canvas_transform):
  proc lv_canvas_transform*(canvas: ptr lv_obj_t_570426883;
                            img: ptr lv_img_dsc_t_570426589; angle: int16;
                            zoom: uint16; offset_x: lv_coord_t_570426467;
                            offset_y: lv_coord_t_570426467; pivot_x: int32;
                            pivot_y: int32; antialias: bool): void {.cdecl,
      importc: "lv_canvas_transform".}
else:
  static :
    hint("Declaration of " & "lv_canvas_transform" &
        " already exists, not redeclaring")
when not declared(lv_canvas_blur_hor):
  proc lv_canvas_blur_hor*(canvas: ptr lv_obj_t_570426883; area: ptr lv_area_t_570426475;
                           r: uint16): void {.cdecl,
      importc: "lv_canvas_blur_hor".}
else:
  static :
    hint("Declaration of " & "lv_canvas_blur_hor" &
        " already exists, not redeclaring")
when not declared(lv_canvas_blur_ver):
  proc lv_canvas_blur_ver*(canvas: ptr lv_obj_t_570426883; area: ptr lv_area_t_570426475;
                           r: uint16): void {.cdecl,
      importc: "lv_canvas_blur_ver".}
else:
  static :
    hint("Declaration of " & "lv_canvas_blur_ver" &
        " already exists, not redeclaring")
when not declared(lv_canvas_fill_bg):
  proc lv_canvas_fill_bg*(canvas: ptr lv_obj_t_570426883; color: lv_color_t_570426405;
                          opa: lv_opa_t_570426521): void {.cdecl,
      importc: "lv_canvas_fill_bg".}
else:
  static :
    hint("Declaration of " & "lv_canvas_fill_bg" &
        " already exists, not redeclaring")
when not declared(lv_canvas_draw_rect):
  proc lv_canvas_draw_rect*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                            y: lv_coord_t_570426467; w: lv_coord_t_570426467;
                            h: lv_coord_t_570426467;
                            draw_dsc: ptr lv_draw_rect_dsc_t_570426653): void {.
      cdecl, importc: "lv_canvas_draw_rect".}
else:
  static :
    hint("Declaration of " & "lv_canvas_draw_rect" &
        " already exists, not redeclaring")
when not declared(lv_canvas_draw_text):
  proc lv_canvas_draw_text*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                            y: lv_coord_t_570426467; max_w: lv_coord_t_570426467;
                            draw_dsc: ptr lv_draw_label_dsc_t_570426659;
                            txt: cstring): void {.cdecl,
      importc: "lv_canvas_draw_text".}
else:
  static :
    hint("Declaration of " & "lv_canvas_draw_text" &
        " already exists, not redeclaring")
when not declared(lv_canvas_draw_img):
  proc lv_canvas_draw_img*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                           y: lv_coord_t_570426467; src: pointer;
                           draw_dsc: ptr lv_draw_img_dsc_t_570426667): void {.
      cdecl, importc: "lv_canvas_draw_img".}
else:
  static :
    hint("Declaration of " & "lv_canvas_draw_img" &
        " already exists, not redeclaring")
when not declared(lv_canvas_draw_line):
  proc lv_canvas_draw_line*(canvas: ptr lv_obj_t_570426883;
                            points: ptr UncheckedArray[lv_point_t_570426471];
                            point_cnt: uint32; draw_dsc: ptr lv_draw_line_dsc_t_570426671): void {.
      cdecl, importc: "lv_canvas_draw_line".}
else:
  static :
    hint("Declaration of " & "lv_canvas_draw_line" &
        " already exists, not redeclaring")
when not declared(lv_canvas_draw_polygon):
  proc lv_canvas_draw_polygon*(canvas: ptr lv_obj_t_570426883;
                               points: ptr UncheckedArray[lv_point_t_570426471];
                               point_cnt: uint32;
                               draw_dsc: ptr lv_draw_rect_dsc_t_570426653): void {.
      cdecl, importc: "lv_canvas_draw_polygon".}
else:
  static :
    hint("Declaration of " & "lv_canvas_draw_polygon" &
        " already exists, not redeclaring")
when not declared(lv_canvas_draw_arc):
  proc lv_canvas_draw_arc*(canvas: ptr lv_obj_t_570426883; x: lv_coord_t_570426467;
                           y: lv_coord_t_570426467; r: lv_coord_t_570426467;
                           start_angle: int32; end_angle: int32;
                           draw_dsc: ptr lv_draw_arc_dsc_t_570426675): void {.
      cdecl, importc: "lv_canvas_draw_arc".}
else:
  static :
    hint("Declaration of " & "lv_canvas_draw_arc" &
        " already exists, not redeclaring")
when not declared(lv_switch_class):
  var lv_switch_class* {.importc: "lv_switch_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_switch_class" &
        " already exists, not redeclaring")
when not declared(lv_switch_create):
  proc lv_switch_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_switch_create".}
else:
  static :
    hint("Declaration of " & "lv_switch_create" &
        " already exists, not redeclaring")
when not declared(LV_LAYOUT_FLEX):
  var LV_LAYOUT_FLEX* {.importc: "LV_LAYOUT_FLEX".}: uint16
else:
  static :
    hint("Declaration of " & "LV_LAYOUT_FLEX" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_FLEX_FLOW):
  var LV_STYLE_FLEX_FLOW* {.importc: "LV_STYLE_FLEX_FLOW".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_FLEX_FLOW" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_FLEX_MAIN_PLACE):
  var LV_STYLE_FLEX_MAIN_PLACE* {.importc: "LV_STYLE_FLEX_MAIN_PLACE".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_FLEX_MAIN_PLACE" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_FLEX_CROSS_PLACE):
  var LV_STYLE_FLEX_CROSS_PLACE* {.importc: "LV_STYLE_FLEX_CROSS_PLACE".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_FLEX_CROSS_PLACE" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_FLEX_TRACK_PLACE):
  var LV_STYLE_FLEX_TRACK_PLACE* {.importc: "LV_STYLE_FLEX_TRACK_PLACE".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_FLEX_TRACK_PLACE" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_FLEX_GROW):
  var LV_STYLE_FLEX_GROW* {.importc: "LV_STYLE_FLEX_GROW".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_FLEX_GROW" &
        " already exists, not redeclaring")
when not declared(lv_flex_init):
  proc lv_flex_init*(): void {.cdecl, importc: "lv_flex_init".}
else:
  static :
    hint("Declaration of " & "lv_flex_init" & " already exists, not redeclaring")
when not declared(lv_obj_set_flex_flow):
  proc lv_obj_set_flex_flow*(obj: ptr lv_obj_t_570426883; flow: lv_flex_flow_t_570427043): void {.
      cdecl, importc: "lv_obj_set_flex_flow".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_flex_flow" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_flex_align):
  proc lv_obj_set_flex_align*(obj: ptr lv_obj_t_570426883;
                              main_place: lv_flex_align_t_570427039;
                              cross_place: lv_flex_align_t_570427039;
                              track_cross_place: lv_flex_align_t_570427039): void {.
      cdecl, importc: "lv_obj_set_flex_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_flex_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_flex_grow):
  proc lv_obj_set_flex_grow*(obj: ptr lv_obj_t_570426883; grow: uint8): void {.
      cdecl, importc: "lv_obj_set_flex_grow".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_flex_grow" &
        " already exists, not redeclaring")
when not declared(lv_style_set_flex_flow):
  proc lv_style_set_flex_flow*(style: ptr lv_style_t_570426579;
                               value: lv_flex_flow_t_570427043): void {.cdecl,
      importc: "lv_style_set_flex_flow".}
else:
  static :
    hint("Declaration of " & "lv_style_set_flex_flow" &
        " already exists, not redeclaring")
when not declared(lv_style_set_flex_main_place):
  proc lv_style_set_flex_main_place*(style: ptr lv_style_t_570426579;
                                     value: lv_flex_align_t_570427039): void {.
      cdecl, importc: "lv_style_set_flex_main_place".}
else:
  static :
    hint("Declaration of " & "lv_style_set_flex_main_place" &
        " already exists, not redeclaring")
when not declared(lv_style_set_flex_cross_place):
  proc lv_style_set_flex_cross_place*(style: ptr lv_style_t_570426579;
                                      value: lv_flex_align_t_570427039): void {.
      cdecl, importc: "lv_style_set_flex_cross_place".}
else:
  static :
    hint("Declaration of " & "lv_style_set_flex_cross_place" &
        " already exists, not redeclaring")
when not declared(lv_style_set_flex_track_place):
  proc lv_style_set_flex_track_place*(style: ptr lv_style_t_570426579;
                                      value: lv_flex_align_t_570427039): void {.
      cdecl, importc: "lv_style_set_flex_track_place".}
else:
  static :
    hint("Declaration of " & "lv_style_set_flex_track_place" &
        " already exists, not redeclaring")
when not declared(lv_style_set_flex_grow):
  proc lv_style_set_flex_grow*(style: ptr lv_style_t_570426579; value: uint8): void {.
      cdecl, importc: "lv_style_set_flex_grow".}
else:
  static :
    hint("Declaration of " & "lv_style_set_flex_grow" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_flex_flow):
  proc lv_obj_set_style_flex_flow*(obj: ptr lv_obj_t_570426883;
                                   value: lv_flex_flow_t_570427043;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_flex_flow".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_flex_flow" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_flex_main_place):
  proc lv_obj_set_style_flex_main_place*(obj: ptr lv_obj_t_570426883;
      value: lv_flex_align_t_570427039; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_flex_main_place".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_flex_main_place" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_flex_cross_place):
  proc lv_obj_set_style_flex_cross_place*(obj: ptr lv_obj_t_570426883;
      value: lv_flex_align_t_570427039; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_flex_cross_place".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_flex_cross_place" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_flex_track_place):
  proc lv_obj_set_style_flex_track_place*(obj: ptr lv_obj_t_570426883;
      value: lv_flex_align_t_570427039; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_flex_track_place".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_flex_track_place" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_flex_grow):
  proc lv_obj_set_style_flex_grow*(obj: ptr lv_obj_t_570426883; value: uint8;
                                   selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_flex_grow".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_flex_grow" &
        " already exists, not redeclaring")
when not declared(LV_LAYOUT_GRID):
  var LV_LAYOUT_GRID* {.importc: "LV_LAYOUT_GRID".}: uint16
else:
  static :
    hint("Declaration of " & "LV_LAYOUT_GRID" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_COLUMN_DSC_ARRAY):
  var LV_STYLE_GRID_COLUMN_DSC_ARRAY* {.importc: "LV_STYLE_GRID_COLUMN_DSC_ARRAY".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_COLUMN_DSC_ARRAY" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_COLUMN_ALIGN):
  var LV_STYLE_GRID_COLUMN_ALIGN* {.importc: "LV_STYLE_GRID_COLUMN_ALIGN".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_COLUMN_ALIGN" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_ROW_DSC_ARRAY):
  var LV_STYLE_GRID_ROW_DSC_ARRAY* {.importc: "LV_STYLE_GRID_ROW_DSC_ARRAY".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_ROW_DSC_ARRAY" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_ROW_ALIGN):
  var LV_STYLE_GRID_ROW_ALIGN* {.importc: "LV_STYLE_GRID_ROW_ALIGN".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_ROW_ALIGN" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_CELL_COLUMN_POS):
  var LV_STYLE_GRID_CELL_COLUMN_POS* {.importc: "LV_STYLE_GRID_CELL_COLUMN_POS".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_CELL_COLUMN_POS" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_CELL_COLUMN_SPAN):
  var LV_STYLE_GRID_CELL_COLUMN_SPAN* {.importc: "LV_STYLE_GRID_CELL_COLUMN_SPAN".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_CELL_COLUMN_SPAN" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_CELL_X_ALIGN):
  var LV_STYLE_GRID_CELL_X_ALIGN* {.importc: "LV_STYLE_GRID_CELL_X_ALIGN".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_CELL_X_ALIGN" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_CELL_ROW_POS):
  var LV_STYLE_GRID_CELL_ROW_POS* {.importc: "LV_STYLE_GRID_CELL_ROW_POS".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_CELL_ROW_POS" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_CELL_ROW_SPAN):
  var LV_STYLE_GRID_CELL_ROW_SPAN* {.importc: "LV_STYLE_GRID_CELL_ROW_SPAN".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_CELL_ROW_SPAN" &
        " already exists, not redeclaring")
when not declared(LV_STYLE_GRID_CELL_Y_ALIGN):
  var LV_STYLE_GRID_CELL_Y_ALIGN* {.importc: "LV_STYLE_GRID_CELL_Y_ALIGN".}: lv_style_prop_t_570426565
else:
  static :
    hint("Declaration of " & "LV_STYLE_GRID_CELL_Y_ALIGN" &
        " already exists, not redeclaring")
when not declared(lv_grid_init):
  proc lv_grid_init*(): void {.cdecl, importc: "lv_grid_init".}
else:
  static :
    hint("Declaration of " & "lv_grid_init" & " already exists, not redeclaring")
when not declared(lv_obj_set_grid_dsc_array):
  proc lv_obj_set_grid_dsc_array*(obj: ptr lv_obj_t_570426883;
                                  col_dsc: ptr UncheckedArray[lv_coord_t_570426467];
                                  row_dsc: ptr UncheckedArray[lv_coord_t_570426467]): void {.
      cdecl, importc: "lv_obj_set_grid_dsc_array".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_grid_dsc_array" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_grid_align):
  proc lv_obj_set_grid_align*(obj: ptr lv_obj_t_570426883;
                              column_align: lv_grid_align_t_570427047;
                              row_align: lv_grid_align_t_570427047): void {.
      cdecl, importc: "lv_obj_set_grid_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_grid_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_grid_cell):
  proc lv_obj_set_grid_cell*(obj: ptr lv_obj_t_570426883;
                             column_align: lv_grid_align_t_570427047;
                             col_pos: uint8; col_span: uint8;
                             row_align: lv_grid_align_t_570427047;
                             row_pos: uint8; row_span: uint8): void {.cdecl,
      importc: "lv_obj_set_grid_cell".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_grid_cell" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_row_dsc_array):
  proc lv_style_set_grid_row_dsc_array*(style: ptr lv_style_t_570426579;
                                        value: ptr UncheckedArray[lv_coord_t_570426467]): void {.
      cdecl, importc: "lv_style_set_grid_row_dsc_array".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_row_dsc_array" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_column_dsc_array):
  proc lv_style_set_grid_column_dsc_array*(style: ptr lv_style_t_570426579;
      value: ptr UncheckedArray[lv_coord_t_570426467]): void {.cdecl,
      importc: "lv_style_set_grid_column_dsc_array".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_column_dsc_array" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_row_align):
  proc lv_style_set_grid_row_align*(style: ptr lv_style_t_570426579;
                                    value: lv_grid_align_t_570427047): void {.
      cdecl, importc: "lv_style_set_grid_row_align".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_row_align" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_column_align):
  proc lv_style_set_grid_column_align*(style: ptr lv_style_t_570426579;
                                       value: lv_grid_align_t_570427047): void {.
      cdecl, importc: "lv_style_set_grid_column_align".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_column_align" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_cell_column_pos):
  proc lv_style_set_grid_cell_column_pos*(style: ptr lv_style_t_570426579;
      value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_grid_cell_column_pos".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_cell_column_pos" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_cell_column_span):
  proc lv_style_set_grid_cell_column_span*(style: ptr lv_style_t_570426579;
      value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_style_set_grid_cell_column_span".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_cell_column_span" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_cell_row_pos):
  proc lv_style_set_grid_cell_row_pos*(style: ptr lv_style_t_570426579;
                                       value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_grid_cell_row_pos".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_cell_row_pos" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_cell_row_span):
  proc lv_style_set_grid_cell_row_span*(style: ptr lv_style_t_570426579;
                                        value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_grid_cell_row_span".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_cell_row_span" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_cell_x_align):
  proc lv_style_set_grid_cell_x_align*(style: ptr lv_style_t_570426579;
                                       value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_grid_cell_x_align".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_cell_x_align" &
        " already exists, not redeclaring")
when not declared(lv_style_set_grid_cell_y_align):
  proc lv_style_set_grid_cell_y_align*(style: ptr lv_style_t_570426579;
                                       value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_style_set_grid_cell_y_align".}
else:
  static :
    hint("Declaration of " & "lv_style_set_grid_cell_y_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_row_dsc_array):
  proc lv_obj_set_style_grid_row_dsc_array*(obj: ptr lv_obj_t_570426883;
      value: ptr UncheckedArray[lv_coord_t_570426467];
      selector: lv_style_selector_t_570426813): void {.cdecl,
      importc: "lv_obj_set_style_grid_row_dsc_array".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_row_dsc_array" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_column_dsc_array):
  proc lv_obj_set_style_grid_column_dsc_array*(obj: ptr lv_obj_t_570426883;
      value: ptr UncheckedArray[lv_coord_t_570426467];
      selector: lv_style_selector_t_570426813): void {.cdecl,
      importc: "lv_obj_set_style_grid_column_dsc_array".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_column_dsc_array" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_row_align):
  proc lv_obj_set_style_grid_row_align*(obj: ptr lv_obj_t_570426883;
                                        value: lv_grid_align_t_570427047;
                                        selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_row_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_row_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_column_align):
  proc lv_obj_set_style_grid_column_align*(obj: ptr lv_obj_t_570426883;
      value: lv_grid_align_t_570427047; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_column_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_column_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_cell_column_pos):
  proc lv_obj_set_style_grid_cell_column_pos*(obj: ptr lv_obj_t_570426883;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_cell_column_pos".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_cell_column_pos" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_cell_column_span):
  proc lv_obj_set_style_grid_cell_column_span*(obj: ptr lv_obj_t_570426883;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_cell_column_span".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_cell_column_span" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_cell_row_pos):
  proc lv_obj_set_style_grid_cell_row_pos*(obj: ptr lv_obj_t_570426883;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_cell_row_pos".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_cell_row_pos" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_cell_row_span):
  proc lv_obj_set_style_grid_cell_row_span*(obj: ptr lv_obj_t_570426883;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_cell_row_span".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_cell_row_span" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_cell_x_align):
  proc lv_obj_set_style_grid_cell_x_align*(obj: ptr lv_obj_t_570426883;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_cell_x_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_cell_x_align" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_style_grid_cell_y_align):
  proc lv_obj_set_style_grid_cell_y_align*(obj: ptr lv_obj_t_570426883;
      value: lv_coord_t_570426467; selector: lv_style_selector_t_570426813): void {.
      cdecl, importc: "lv_obj_set_style_grid_cell_y_align".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_style_grid_cell_y_align" &
        " already exists, not redeclaring")
when not declared(lv_theme_default_init):
  proc lv_theme_default_init*(disp: ptr lv_disp_t_570426761;
                              color_primary: lv_color_t_570426405;
                              color_secondary: lv_color_t_570426405; dark: bool;
                              font: ptr lv_font_t_570426497): ptr lv_theme_t_570426887 {.
      cdecl, importc: "lv_theme_default_init".}
else:
  static :
    hint("Declaration of " & "lv_theme_default_init" &
        " already exists, not redeclaring")
when not declared(lv_theme_default_get):
  proc lv_theme_default_get*(): ptr lv_theme_t_570426887 {.cdecl,
      importc: "lv_theme_default_get".}
else:
  static :
    hint("Declaration of " & "lv_theme_default_get" &
        " already exists, not redeclaring")
when not declared(lv_theme_default_is_inited):
  proc lv_theme_default_is_inited*(): bool {.cdecl,
      importc: "lv_theme_default_is_inited".}
else:
  static :
    hint("Declaration of " & "lv_theme_default_is_inited" &
        " already exists, not redeclaring")
when not declared(lv_theme_mono_init):
  proc lv_theme_mono_init*(disp: ptr lv_disp_t_570426761; dark_bg: bool;
                           font: ptr lv_font_t_570426497): ptr lv_theme_t_570426887 {.
      cdecl, importc: "lv_theme_mono_init".}
else:
  static :
    hint("Declaration of " & "lv_theme_mono_init" &
        " already exists, not redeclaring")
when not declared(lv_theme_mono_is_inited):
  proc lv_theme_mono_is_inited*(): bool {.cdecl,
      importc: "lv_theme_mono_is_inited".}
else:
  static :
    hint("Declaration of " & "lv_theme_mono_is_inited" &
        " already exists, not redeclaring")
when not declared(lv_theme_basic_init):
  proc lv_theme_basic_init*(disp: ptr lv_disp_t_570426761): ptr lv_theme_t_570426887 {.
      cdecl, importc: "lv_theme_basic_init".}
else:
  static :
    hint("Declaration of " & "lv_theme_basic_init" &
        " already exists, not redeclaring")
when not declared(lv_theme_basic_is_inited):
  proc lv_theme_basic_is_inited*(): bool {.cdecl,
      importc: "lv_theme_basic_is_inited".}
else:
  static :
    hint("Declaration of " & "lv_theme_basic_is_inited" &
        " already exists, not redeclaring")
when not declared(lv_animimg_class):
  var lv_animimg_class* {.importc: "lv_animimg_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_animimg_class" &
        " already exists, not redeclaring")
when not declared(lv_animimg_create):
  proc lv_animimg_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_animimg_create".}
else:
  static :
    hint("Declaration of " & "lv_animimg_create" &
        " already exists, not redeclaring")
when not declared(lv_animimg_set_src):
  proc lv_animimg_set_src*(img: ptr lv_obj_t_570426883;
                           dsc: ptr UncheckedArray[pointer]; num: uint8): void {.
      cdecl, importc: "lv_animimg_set_src".}
else:
  static :
    hint("Declaration of " & "lv_animimg_set_src" &
        " already exists, not redeclaring")
when not declared(lv_animimg_start):
  proc lv_animimg_start*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_animimg_start".}
else:
  static :
    hint("Declaration of " & "lv_animimg_start" &
        " already exists, not redeclaring")
when not declared(lv_animimg_set_duration):
  proc lv_animimg_set_duration*(img: ptr lv_obj_t_570426883; duration: uint32): void {.
      cdecl, importc: "lv_animimg_set_duration".}
else:
  static :
    hint("Declaration of " & "lv_animimg_set_duration" &
        " already exists, not redeclaring")
when not declared(lv_animimg_set_repeat_count):
  proc lv_animimg_set_repeat_count*(img: ptr lv_obj_t_570426883; count: uint16): void {.
      cdecl, importc: "lv_animimg_set_repeat_count".}
else:
  static :
    hint("Declaration of " & "lv_animimg_set_repeat_count" &
        " already exists, not redeclaring")
when not declared(lv_calendar_class):
  var lv_calendar_class* {.importc: "lv_calendar_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_calendar_class" &
        " already exists, not redeclaring")
when not declared(lv_calendar_create):
  proc lv_calendar_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_calendar_create".}
else:
  static :
    hint("Declaration of " & "lv_calendar_create" &
        " already exists, not redeclaring")
when not declared(lv_calendar_set_today_date):
  proc lv_calendar_set_today_date*(obj: ptr lv_obj_t_570426883; year: uint32;
                                   month: uint32; day: uint32): void {.cdecl,
      importc: "lv_calendar_set_today_date".}
else:
  static :
    hint("Declaration of " & "lv_calendar_set_today_date" &
        " already exists, not redeclaring")
when not declared(lv_calendar_set_showed_date):
  proc lv_calendar_set_showed_date*(obj: ptr lv_obj_t_570426883; year: uint32;
                                    month: uint32): void {.cdecl,
      importc: "lv_calendar_set_showed_date".}
else:
  static :
    hint("Declaration of " & "lv_calendar_set_showed_date" &
        " already exists, not redeclaring")
when not declared(lv_calendar_set_highlighted_dates):
  proc lv_calendar_set_highlighted_dates*(obj: ptr lv_obj_t_570426883;
      highlighted: ptr UncheckedArray[lv_calendar_date_t_570427059];
      date_num: uint16): void {.cdecl,
                                importc: "lv_calendar_set_highlighted_dates".}
else:
  static :
    hint("Declaration of " & "lv_calendar_set_highlighted_dates" &
        " already exists, not redeclaring")
when not declared(lv_calendar_set_day_names):
  proc lv_calendar_set_day_names*(obj: ptr lv_obj_t_570426883;
                                  day_names: ptr cstring): void {.cdecl,
      importc: "lv_calendar_set_day_names".}
else:
  static :
    hint("Declaration of " & "lv_calendar_set_day_names" &
        " already exists, not redeclaring")
when not declared(lv_calendar_get_btnmatrix):
  proc lv_calendar_get_btnmatrix*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_calendar_get_btnmatrix".}
else:
  static :
    hint("Declaration of " & "lv_calendar_get_btnmatrix" &
        " already exists, not redeclaring")
when not declared(lv_calendar_get_today_date):
  proc lv_calendar_get_today_date*(calendar: ptr lv_obj_t_570426883): ptr lv_calendar_date_t_570427059 {.
      cdecl, importc: "lv_calendar_get_today_date".}
else:
  static :
    hint("Declaration of " & "lv_calendar_get_today_date" &
        " already exists, not redeclaring")
when not declared(lv_calendar_get_showed_date):
  proc lv_calendar_get_showed_date*(calendar: ptr lv_obj_t_570426883): ptr lv_calendar_date_t_570427059 {.
      cdecl, importc: "lv_calendar_get_showed_date".}
else:
  static :
    hint("Declaration of " & "lv_calendar_get_showed_date" &
        " already exists, not redeclaring")
when not declared(lv_calendar_get_highlighted_dates):
  proc lv_calendar_get_highlighted_dates*(calendar: ptr lv_obj_t_570426883): ptr lv_calendar_date_t_570427059 {.
      cdecl, importc: "lv_calendar_get_highlighted_dates".}
else:
  static :
    hint("Declaration of " & "lv_calendar_get_highlighted_dates" &
        " already exists, not redeclaring")
when not declared(lv_calendar_get_highlighted_dates_num):
  proc lv_calendar_get_highlighted_dates_num*(calendar: ptr lv_obj_t_570426883): uint16 {.
      cdecl, importc: "lv_calendar_get_highlighted_dates_num".}
else:
  static :
    hint("Declaration of " & "lv_calendar_get_highlighted_dates_num" &
        " already exists, not redeclaring")
when not declared(lv_calendar_get_pressed_date):
  proc lv_calendar_get_pressed_date*(calendar: ptr lv_obj_t_570426883;
                                     date: ptr lv_calendar_date_t_570427059): lv_res_t_570426407 {.
      cdecl, importc: "lv_calendar_get_pressed_date".}
else:
  static :
    hint("Declaration of " & "lv_calendar_get_pressed_date" &
        " already exists, not redeclaring")
when not declared(lv_calendar_header_arrow_class):
  var lv_calendar_header_arrow_class* {.importc: "lv_calendar_header_arrow_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_calendar_header_arrow_class" &
        " already exists, not redeclaring")
when not declared(lv_calendar_header_arrow_create):
  proc lv_calendar_header_arrow_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_calendar_header_arrow_create".}
else:
  static :
    hint("Declaration of " & "lv_calendar_header_arrow_create" &
        " already exists, not redeclaring")
when not declared(lv_calendar_header_dropdown_class):
  var lv_calendar_header_dropdown_class* {.
      importc: "lv_calendar_header_dropdown_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_calendar_header_dropdown_class" &
        " already exists, not redeclaring")
when not declared(lv_calendar_header_dropdown_create):
  proc lv_calendar_header_dropdown_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_calendar_header_dropdown_create".}
else:
  static :
    hint("Declaration of " & "lv_calendar_header_dropdown_create" &
        " already exists, not redeclaring")
when not declared(lv_chart_class):
  var lv_chart_class* {.importc: "lv_chart_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_chart_class" &
        " already exists, not redeclaring")
when not declared(lv_chart_create):
  proc lv_chart_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_chart_create".}
else:
  static :
    hint("Declaration of " & "lv_chart_create" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_type):
  proc lv_chart_set_type*(obj: ptr lv_obj_t_570426883; type_arg: lv_chart_type_t_570427065): void {.
      cdecl, importc: "lv_chart_set_type".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_type" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_point_count):
  proc lv_chart_set_point_count*(obj: ptr lv_obj_t_570426883; cnt: uint16): void {.
      cdecl, importc: "lv_chart_set_point_count".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_point_count" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_range):
  proc lv_chart_set_range*(obj: ptr lv_obj_t_570426883; axis: lv_chart_axis_t_570427069;
                           min: lv_coord_t_570426467; max: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_chart_set_range".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_range" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_update_mode):
  proc lv_chart_set_update_mode*(obj: ptr lv_obj_t_570426883;
                                 update_mode: lv_chart_update_mode_t_570427067): void {.
      cdecl, importc: "lv_chart_set_update_mode".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_update_mode" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_div_line_count):
  proc lv_chart_set_div_line_count*(obj: ptr lv_obj_t_570426883; hdiv: uint8;
                                    vdiv: uint8): void {.cdecl,
      importc: "lv_chart_set_div_line_count".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_div_line_count" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_zoom_x):
  proc lv_chart_set_zoom_x*(obj: ptr lv_obj_t_570426883; zoom_x: uint16): void {.
      cdecl, importc: "lv_chart_set_zoom_x".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_zoom_x" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_zoom_y):
  proc lv_chart_set_zoom_y*(obj: ptr lv_obj_t_570426883; zoom_y: uint16): void {.
      cdecl, importc: "lv_chart_set_zoom_y".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_zoom_y" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_zoom_x):
  proc lv_chart_get_zoom_x*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_chart_get_zoom_x".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_zoom_x" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_zoom_y):
  proc lv_chart_get_zoom_y*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_chart_get_zoom_y".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_zoom_y" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_axis_tick):
  proc lv_chart_set_axis_tick*(obj: ptr lv_obj_t_570426883;
                               axis: lv_chart_axis_t_570427069;
                               major_len: lv_coord_t_570426467;
                               minor_len: lv_coord_t_570426467;
                               major_cnt: lv_coord_t_570426467;
                               minor_cnt: lv_coord_t_570426467; label_en: bool;
                               draw_size: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_chart_set_axis_tick".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_axis_tick" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_type):
  proc lv_chart_get_type*(obj: ptr lv_obj_t_570426883): lv_chart_type_t_570427065 {.
      cdecl, importc: "lv_chart_get_type".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_type" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_point_count):
  proc lv_chart_get_point_count*(obj: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_chart_get_point_count".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_point_count" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_x_start_point):
  proc lv_chart_get_x_start_point*(obj: ptr lv_obj_t_570426883;
                                   ser: ptr lv_chart_series_t_570427073): uint16 {.
      cdecl, importc: "lv_chart_get_x_start_point".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_x_start_point" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_point_pos_by_id):
  proc lv_chart_get_point_pos_by_id*(obj: ptr lv_obj_t_570426883;
                                     ser: ptr lv_chart_series_t_570427073;
                                     id: uint16; p_out: ptr lv_point_t_570426471): void {.
      cdecl, importc: "lv_chart_get_point_pos_by_id".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_point_pos_by_id" &
        " already exists, not redeclaring")
when not declared(lv_chart_refresh):
  proc lv_chart_refresh*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_chart_refresh".}
else:
  static :
    hint("Declaration of " & "lv_chart_refresh" &
        " already exists, not redeclaring")
when not declared(lv_chart_add_series):
  proc lv_chart_add_series*(obj: ptr lv_obj_t_570426883; color: lv_color_t_570426405;
                            axis: lv_chart_axis_t_570427069): ptr lv_chart_series_t_570427073 {.
      cdecl, importc: "lv_chart_add_series".}
else:
  static :
    hint("Declaration of " & "lv_chart_add_series" &
        " already exists, not redeclaring")
when not declared(lv_chart_remove_series):
  proc lv_chart_remove_series*(obj: ptr lv_obj_t_570426883;
                               series: ptr lv_chart_series_t_570427073): void {.
      cdecl, importc: "lv_chart_remove_series".}
else:
  static :
    hint("Declaration of " & "lv_chart_remove_series" &
        " already exists, not redeclaring")
when not declared(lv_chart_hide_series):
  proc lv_chart_hide_series*(chart: ptr lv_obj_t_570426883;
                             series: ptr lv_chart_series_t_570427073; hide: bool): void {.
      cdecl, importc: "lv_chart_hide_series".}
else:
  static :
    hint("Declaration of " & "lv_chart_hide_series" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_series_color):
  proc lv_chart_set_series_color*(chart: ptr lv_obj_t_570426883;
                                  series: ptr lv_chart_series_t_570427073;
                                  color: lv_color_t_570426405): void {.cdecl,
      importc: "lv_chart_set_series_color".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_series_color" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_x_start_point):
  proc lv_chart_set_x_start_point*(obj: ptr lv_obj_t_570426883;
                                   ser: ptr lv_chart_series_t_570427073;
                                   id: uint16): void {.cdecl,
      importc: "lv_chart_set_x_start_point".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_x_start_point" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_series_next):
  proc lv_chart_get_series_next*(chart: ptr lv_obj_t_570426883;
                                 ser: ptr lv_chart_series_t_570427073): ptr lv_chart_series_t_570427073 {.
      cdecl, importc: "lv_chart_get_series_next".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_series_next" &
        " already exists, not redeclaring")
when not declared(lv_chart_add_cursor):
  proc lv_chart_add_cursor*(obj: ptr lv_obj_t_570426883; color: lv_color_t_570426405;
                            dir: lv_dir_t_570426479): ptr lv_chart_cursor_t_570427077 {.
      cdecl, importc: "lv_chart_add_cursor".}
else:
  static :
    hint("Declaration of " & "lv_chart_add_cursor" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_cursor_pos):
  proc lv_chart_set_cursor_pos*(chart: ptr lv_obj_t_570426883;
                                cursor: ptr lv_chart_cursor_t_570427077;
                                pos: ptr lv_point_t_570426471): void {.cdecl,
      importc: "lv_chart_set_cursor_pos".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_cursor_pos" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_cursor_point):
  proc lv_chart_set_cursor_point*(chart: ptr lv_obj_t_570426883;
                                  cursor: ptr lv_chart_cursor_t_570427077;
                                  ser: ptr lv_chart_series_t_570427073;
                                  point_id: uint16): void {.cdecl,
      importc: "lv_chart_set_cursor_point".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_cursor_point" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_cursor_point):
  proc lv_chart_get_cursor_point*(chart: ptr lv_obj_t_570426883;
                                  cursor: ptr lv_chart_cursor_t_570427077): lv_point_t_570426471 {.
      cdecl, importc: "lv_chart_get_cursor_point".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_cursor_point" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_all_value):
  proc lv_chart_set_all_value*(obj: ptr lv_obj_t_570426883;
                               ser: ptr lv_chart_series_t_570427073;
                               value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_chart_set_all_value".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_all_value" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_next_value):
  proc lv_chart_set_next_value*(obj: ptr lv_obj_t_570426883;
                                ser: ptr lv_chart_series_t_570427073;
                                value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_chart_set_next_value".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_next_value" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_next_value2):
  proc lv_chart_set_next_value2*(obj: ptr lv_obj_t_570426883;
                                 ser: ptr lv_chart_series_t_570427073;
                                 x_value: lv_coord_t_570426467;
                                 y_value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_chart_set_next_value2".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_next_value2" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_value_by_id):
  proc lv_chart_set_value_by_id*(obj: ptr lv_obj_t_570426883;
                                 ser: ptr lv_chart_series_t_570427073;
                                 id: uint16; value: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_chart_set_value_by_id".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_value_by_id" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_value_by_id2):
  proc lv_chart_set_value_by_id2*(obj: ptr lv_obj_t_570426883;
                                  ser: ptr lv_chart_series_t_570427073;
                                  id: uint16; x_value: lv_coord_t_570426467;
                                  y_value: lv_coord_t_570426467): void {.cdecl,
      importc: "lv_chart_set_value_by_id2".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_value_by_id2" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_ext_y_array):
  proc lv_chart_set_ext_y_array*(obj: ptr lv_obj_t_570426883;
                                 ser: ptr lv_chart_series_t_570427073;
                                 array: ptr UncheckedArray[lv_coord_t_570426467]): void {.
      cdecl, importc: "lv_chart_set_ext_y_array".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_ext_y_array" &
        " already exists, not redeclaring")
when not declared(lv_chart_set_ext_x_array):
  proc lv_chart_set_ext_x_array*(obj: ptr lv_obj_t_570426883;
                                 ser: ptr lv_chart_series_t_570427073;
                                 array: ptr UncheckedArray[lv_coord_t_570426467]): void {.
      cdecl, importc: "lv_chart_set_ext_x_array".}
else:
  static :
    hint("Declaration of " & "lv_chart_set_ext_x_array" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_y_array):
  proc lv_chart_get_y_array*(obj: ptr lv_obj_t_570426883;
                             ser: ptr lv_chart_series_t_570427073): ptr lv_coord_t_570426467 {.
      cdecl, importc: "lv_chart_get_y_array".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_y_array" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_x_array):
  proc lv_chart_get_x_array*(obj: ptr lv_obj_t_570426883;
                             ser: ptr lv_chart_series_t_570427073): ptr lv_coord_t_570426467 {.
      cdecl, importc: "lv_chart_get_x_array".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_x_array" &
        " already exists, not redeclaring")
when not declared(lv_chart_get_pressed_point):
  proc lv_chart_get_pressed_point*(obj: ptr lv_obj_t_570426883): uint32 {.cdecl,
      importc: "lv_chart_get_pressed_point".}
else:
  static :
    hint("Declaration of " & "lv_chart_get_pressed_point" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_class):
  var lv_keyboard_class* {.importc: "lv_keyboard_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_keyboard_class" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_create):
  proc lv_keyboard_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_keyboard_create".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_create" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_set_textarea):
  proc lv_keyboard_set_textarea*(kb: ptr lv_obj_t_570426883; ta: ptr lv_obj_t_570426883): void {.
      cdecl, importc: "lv_keyboard_set_textarea".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_set_textarea" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_set_mode):
  proc lv_keyboard_set_mode*(kb: ptr lv_obj_t_570426883;
                             mode: lv_keyboard_mode_t_570427091): void {.cdecl,
      importc: "lv_keyboard_set_mode".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_set_mode" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_set_popovers):
  proc lv_keyboard_set_popovers*(kb: ptr lv_obj_t_570426883; en: bool): void {.
      cdecl, importc: "lv_keyboard_set_popovers".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_set_popovers" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_set_map):
  proc lv_keyboard_set_map*(kb: ptr lv_obj_t_570426883;
                            mode: lv_keyboard_mode_t_570427091;
                            map: ptr UncheckedArray[cstring];
                            ctrl_map: ptr UncheckedArray[lv_btnmatrix_ctrl_t_570426999]): void {.
      cdecl, importc: "lv_keyboard_set_map".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_set_map" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_get_textarea):
  proc lv_keyboard_get_textarea*(kb: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_keyboard_get_textarea".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_get_textarea" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_get_mode):
  proc lv_keyboard_get_mode*(kb: ptr lv_obj_t_570426883): lv_keyboard_mode_t_570427091 {.
      cdecl, importc: "lv_keyboard_get_mode".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_get_mode" &
        " already exists, not redeclaring")
when not declared(lv_btnmatrix_get_popovers):
  proc lv_btnmatrix_get_popovers*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_btnmatrix_get_popovers".}
else:
  static :
    hint("Declaration of " & "lv_btnmatrix_get_popovers" &
        " already exists, not redeclaring")
when not declared(lv_keyboard_def_event_cb):
  proc lv_keyboard_def_event_cb*(e: ptr lv_event_t_570426855): void {.cdecl,
      importc: "lv_keyboard_def_event_cb".}
else:
  static :
    hint("Declaration of " & "lv_keyboard_def_event_cb" &
        " already exists, not redeclaring")
when not declared(lv_list_class):
  var lv_list_class* {.importc: "lv_list_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_list_class" &
        " already exists, not redeclaring")
when not declared(lv_list_text_class):
  var lv_list_text_class* {.importc: "lv_list_text_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_list_text_class" &
        " already exists, not redeclaring")
when not declared(lv_list_btn_class):
  var lv_list_btn_class* {.importc: "lv_list_btn_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_list_btn_class" &
        " already exists, not redeclaring")
when not declared(lv_list_create):
  proc lv_list_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_list_create".}
else:
  static :
    hint("Declaration of " & "lv_list_create" &
        " already exists, not redeclaring")
when not declared(lv_list_add_text):
  proc lv_list_add_text*(list: ptr lv_obj_t_570426883; txt: cstring): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_list_add_text".}
else:
  static :
    hint("Declaration of " & "lv_list_add_text" &
        " already exists, not redeclaring")
when not declared(lv_list_add_btn):
  proc lv_list_add_btn*(list: ptr lv_obj_t_570426883; icon: pointer;
                        txt: cstring): ptr lv_obj_t_570426883 {.cdecl,
      importc: "lv_list_add_btn".}
else:
  static :
    hint("Declaration of " & "lv_list_add_btn" &
        " already exists, not redeclaring")
when not declared(lv_list_get_btn_text):
  proc lv_list_get_btn_text*(list: ptr lv_obj_t_570426883; btn: ptr lv_obj_t_570426883): cstring {.
      cdecl, importc: "lv_list_get_btn_text".}
else:
  static :
    hint("Declaration of " & "lv_list_get_btn_text" &
        " already exists, not redeclaring")
when not declared(lv_menu_class):
  var lv_menu_class* {.importc: "lv_menu_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_page_class):
  var lv_menu_page_class* {.importc: "lv_menu_page_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_page_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_cont_class):
  var lv_menu_cont_class* {.importc: "lv_menu_cont_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_cont_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_section_class):
  var lv_menu_section_class* {.importc: "lv_menu_section_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_section_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_separator_class):
  var lv_menu_separator_class* {.importc: "lv_menu_separator_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_separator_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_sidebar_cont_class):
  var lv_menu_sidebar_cont_class* {.importc: "lv_menu_sidebar_cont_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_sidebar_cont_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_main_cont_class):
  var lv_menu_main_cont_class* {.importc: "lv_menu_main_cont_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_main_cont_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_sidebar_header_cont_class):
  var lv_menu_sidebar_header_cont_class* {.
      importc: "lv_menu_sidebar_header_cont_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_sidebar_header_cont_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_main_header_cont_class):
  var lv_menu_main_header_cont_class* {.importc: "lv_menu_main_header_cont_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_menu_main_header_cont_class" &
        " already exists, not redeclaring")
when not declared(lv_menu_create):
  proc lv_menu_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_create".}
else:
  static :
    hint("Declaration of " & "lv_menu_create" &
        " already exists, not redeclaring")
when not declared(lv_menu_page_create):
  proc lv_menu_page_create*(parent: ptr lv_obj_t_570426883; title: cstring): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_page_create".}
else:
  static :
    hint("Declaration of " & "lv_menu_page_create" &
        " already exists, not redeclaring")
when not declared(lv_menu_cont_create):
  proc lv_menu_cont_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_cont_create".}
else:
  static :
    hint("Declaration of " & "lv_menu_cont_create" &
        " already exists, not redeclaring")
when not declared(lv_menu_section_create):
  proc lv_menu_section_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_section_create".}
else:
  static :
    hint("Declaration of " & "lv_menu_section_create" &
        " already exists, not redeclaring")
when not declared(lv_menu_separator_create):
  proc lv_menu_separator_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_separator_create".}
else:
  static :
    hint("Declaration of " & "lv_menu_separator_create" &
        " already exists, not redeclaring")
when not declared(lv_menu_set_page):
  proc lv_menu_set_page*(obj: ptr lv_obj_t_570426883; page: ptr lv_obj_t_570426883): void {.
      cdecl, importc: "lv_menu_set_page".}
else:
  static :
    hint("Declaration of " & "lv_menu_set_page" &
        " already exists, not redeclaring")
when not declared(lv_menu_set_sidebar_page):
  proc lv_menu_set_sidebar_page*(obj: ptr lv_obj_t_570426883; page: ptr lv_obj_t_570426883): void {.
      cdecl, importc: "lv_menu_set_sidebar_page".}
else:
  static :
    hint("Declaration of " & "lv_menu_set_sidebar_page" &
        " already exists, not redeclaring")
when not declared(lv_menu_set_mode_header):
  proc lv_menu_set_mode_header*(obj: ptr lv_obj_t_570426883;
                                mode_header: lv_menu_mode_header_t_570427097): void {.
      cdecl, importc: "lv_menu_set_mode_header".}
else:
  static :
    hint("Declaration of " & "lv_menu_set_mode_header" &
        " already exists, not redeclaring")
when not declared(lv_menu_set_mode_root_back_btn):
  proc lv_menu_set_mode_root_back_btn*(obj: ptr lv_obj_t_570426883;
      mode_root_back_btn: lv_menu_mode_root_back_btn_t_570427099): void {.cdecl,
      importc: "lv_menu_set_mode_root_back_btn".}
else:
  static :
    hint("Declaration of " & "lv_menu_set_mode_root_back_btn" &
        " already exists, not redeclaring")
when not declared(lv_menu_set_load_page_event):
  proc lv_menu_set_load_page_event*(menu: ptr lv_obj_t_570426883;
                                    obj: ptr lv_obj_t_570426883;
                                    page: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_menu_set_load_page_event".}
else:
  static :
    hint("Declaration of " & "lv_menu_set_load_page_event" &
        " already exists, not redeclaring")
when not declared(lv_menu_get_cur_main_page):
  proc lv_menu_get_cur_main_page*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_get_cur_main_page".}
else:
  static :
    hint("Declaration of " & "lv_menu_get_cur_main_page" &
        " already exists, not redeclaring")
when not declared(lv_menu_get_cur_sidebar_page):
  proc lv_menu_get_cur_sidebar_page*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_get_cur_sidebar_page".}
else:
  static :
    hint("Declaration of " & "lv_menu_get_cur_sidebar_page" &
        " already exists, not redeclaring")
when not declared(lv_menu_get_main_header):
  proc lv_menu_get_main_header*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_get_main_header".}
else:
  static :
    hint("Declaration of " & "lv_menu_get_main_header" &
        " already exists, not redeclaring")
when not declared(lv_menu_get_main_header_back_btn):
  proc lv_menu_get_main_header_back_btn*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_get_main_header_back_btn".}
else:
  static :
    hint("Declaration of " & "lv_menu_get_main_header_back_btn" &
        " already exists, not redeclaring")
when not declared(lv_menu_get_sidebar_header):
  proc lv_menu_get_sidebar_header*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_get_sidebar_header".}
else:
  static :
    hint("Declaration of " & "lv_menu_get_sidebar_header" &
        " already exists, not redeclaring")
when not declared(lv_menu_get_sidebar_header_back_btn):
  proc lv_menu_get_sidebar_header_back_btn*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_menu_get_sidebar_header_back_btn".}
else:
  static :
    hint("Declaration of " & "lv_menu_get_sidebar_header_back_btn" &
        " already exists, not redeclaring")
when not declared(lv_menu_back_btn_is_root):
  proc lv_menu_back_btn_is_root*(menu: ptr lv_obj_t_570426883; obj: ptr lv_obj_t_570426883): bool {.
      cdecl, importc: "lv_menu_back_btn_is_root".}
else:
  static :
    hint("Declaration of " & "lv_menu_back_btn_is_root" &
        " already exists, not redeclaring")
when not declared(lv_menu_clear_history):
  proc lv_menu_clear_history*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_menu_clear_history".}
else:
  static :
    hint("Declaration of " & "lv_menu_clear_history" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_class):
  var lv_msgbox_class* {.importc: "lv_msgbox_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_msgbox_class" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_content_class):
  var lv_msgbox_content_class* {.importc: "lv_msgbox_content_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_msgbox_content_class" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_backdrop_class):
  var lv_msgbox_backdrop_class* {.importc: "lv_msgbox_backdrop_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_msgbox_backdrop_class" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_create):
  proc lv_msgbox_create*(parent: ptr lv_obj_t_570426883; title: cstring;
                         txt: cstring; btn_txts: ptr UncheckedArray[cstring];
                         add_close_btn: bool): ptr lv_obj_t_570426883 {.cdecl,
      importc: "lv_msgbox_create".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_create" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_title):
  proc lv_msgbox_get_title*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_msgbox_get_title".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_title" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_close_btn):
  proc lv_msgbox_get_close_btn*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_msgbox_get_close_btn".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_close_btn" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_text):
  proc lv_msgbox_get_text*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_msgbox_get_text".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_text" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_content):
  proc lv_msgbox_get_content*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_msgbox_get_content".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_content" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_btns):
  proc lv_msgbox_get_btns*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_msgbox_get_btns".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_btns" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_active_btn):
  proc lv_msgbox_get_active_btn*(mbox: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_msgbox_get_active_btn".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_active_btn" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_get_active_btn_text):
  proc lv_msgbox_get_active_btn_text*(mbox: ptr lv_obj_t_570426883): cstring {.
      cdecl, importc: "lv_msgbox_get_active_btn_text".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_get_active_btn_text" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_close):
  proc lv_msgbox_close*(mbox: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_msgbox_close".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_close" &
        " already exists, not redeclaring")
when not declared(lv_msgbox_close_async):
  proc lv_msgbox_close_async*(mbox: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_msgbox_close_async".}
else:
  static :
    hint("Declaration of " & "lv_msgbox_close_async" &
        " already exists, not redeclaring")
when not declared(lv_meter_class):
  var lv_meter_class* {.importc: "lv_meter_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_meter_class" &
        " already exists, not redeclaring")
when not declared(lv_meter_create):
  proc lv_meter_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_meter_create".}
else:
  static :
    hint("Declaration of " & "lv_meter_create" &
        " already exists, not redeclaring")
when not declared(lv_meter_add_scale):
  proc lv_meter_add_scale*(obj: ptr lv_obj_t_570426883): ptr lv_meter_scale_t_570427123 {.
      cdecl, importc: "lv_meter_add_scale".}
else:
  static :
    hint("Declaration of " & "lv_meter_add_scale" &
        " already exists, not redeclaring")
when not declared(lv_meter_set_scale_ticks):
  proc lv_meter_set_scale_ticks*(obj: ptr lv_obj_t_570426883;
                                 scale: ptr lv_meter_scale_t_570427123;
                                 cnt: uint16; width: uint16; len: uint16;
                                 color: lv_color_t_570426405): void {.cdecl,
      importc: "lv_meter_set_scale_ticks".}
else:
  static :
    hint("Declaration of " & "lv_meter_set_scale_ticks" &
        " already exists, not redeclaring")
when not declared(lv_meter_set_scale_major_ticks):
  proc lv_meter_set_scale_major_ticks*(obj: ptr lv_obj_t_570426883;
                                       scale: ptr lv_meter_scale_t_570427123;
                                       nth: uint16; width: uint16; len: uint16;
                                       color: lv_color_t_570426405;
                                       label_gap: int16): void {.cdecl,
      importc: "lv_meter_set_scale_major_ticks".}
else:
  static :
    hint("Declaration of " & "lv_meter_set_scale_major_ticks" &
        " already exists, not redeclaring")
when not declared(lv_meter_set_scale_range):
  proc lv_meter_set_scale_range*(obj: ptr lv_obj_t_570426883;
                                 scale: ptr lv_meter_scale_t_570427123;
                                 min: int32; max: int32; angle_range: uint32;
                                 rotation: uint32): void {.cdecl,
      importc: "lv_meter_set_scale_range".}
else:
  static :
    hint("Declaration of " & "lv_meter_set_scale_range" &
        " already exists, not redeclaring")
when not declared(lv_meter_add_needle_line):
  proc lv_meter_add_needle_line*(obj: ptr lv_obj_t_570426883;
                                 scale: ptr lv_meter_scale_t_570427123;
                                 width: uint16; color: lv_color_t_570426405;
                                 r_mod: int16): ptr lv_meter_indicator_t_570427129 {.
      cdecl, importc: "lv_meter_add_needle_line".}
else:
  static :
    hint("Declaration of " & "lv_meter_add_needle_line" &
        " already exists, not redeclaring")
when not declared(lv_meter_add_needle_img):
  proc lv_meter_add_needle_img*(obj: ptr lv_obj_t_570426883;
                                scale: ptr lv_meter_scale_t_570427123;
                                src: pointer; pivot_x: lv_coord_t_570426467;
                                pivot_y: lv_coord_t_570426467): ptr lv_meter_indicator_t_570427129 {.
      cdecl, importc: "lv_meter_add_needle_img".}
else:
  static :
    hint("Declaration of " & "lv_meter_add_needle_img" &
        " already exists, not redeclaring")
when not declared(lv_meter_add_arc):
  proc lv_meter_add_arc*(obj: ptr lv_obj_t_570426883;
                         scale: ptr lv_meter_scale_t_570427123; width: uint16;
                         color: lv_color_t_570426405; r_mod: int16): ptr lv_meter_indicator_t_570427129 {.
      cdecl, importc: "lv_meter_add_arc".}
else:
  static :
    hint("Declaration of " & "lv_meter_add_arc" &
        " already exists, not redeclaring")
when not declared(lv_meter_add_scale_lines):
  proc lv_meter_add_scale_lines*(obj: ptr lv_obj_t_570426883;
                                 scale: ptr lv_meter_scale_t_570427123;
                                 color_start: lv_color_t_570426405;
                                 color_end: lv_color_t_570426405; local: bool;
                                 width_mod: int16): ptr lv_meter_indicator_t_570427129 {.
      cdecl, importc: "lv_meter_add_scale_lines".}
else:
  static :
    hint("Declaration of " & "lv_meter_add_scale_lines" &
        " already exists, not redeclaring")
when not declared(lv_meter_set_indicator_value):
  proc lv_meter_set_indicator_value*(obj: ptr lv_obj_t_570426883;
                                     indic: ptr lv_meter_indicator_t_570427129;
                                     value: int32): void {.cdecl,
      importc: "lv_meter_set_indicator_value".}
else:
  static :
    hint("Declaration of " & "lv_meter_set_indicator_value" &
        " already exists, not redeclaring")
when not declared(lv_meter_set_indicator_start_value):
  proc lv_meter_set_indicator_start_value*(obj: ptr lv_obj_t_570426883;
      indic: ptr lv_meter_indicator_t_570427129; value: int32): void {.cdecl,
      importc: "lv_meter_set_indicator_start_value".}
else:
  static :
    hint("Declaration of " & "lv_meter_set_indicator_start_value" &
        " already exists, not redeclaring")
when not declared(lv_meter_set_indicator_end_value):
  proc lv_meter_set_indicator_end_value*(obj: ptr lv_obj_t_570426883;
      indic: ptr lv_meter_indicator_t_570427129; value: int32): void {.cdecl,
      importc: "lv_meter_set_indicator_end_value".}
else:
  static :
    hint("Declaration of " & "lv_meter_set_indicator_end_value" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_class):
  var lv_spinbox_class* {.importc: "lv_spinbox_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_spinbox_class" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_create):
  proc lv_spinbox_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_spinbox_create".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_create" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_value):
  proc lv_spinbox_set_value*(obj: ptr lv_obj_t_570426883; i: int32): void {.
      cdecl, importc: "lv_spinbox_set_value".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_value" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_rollover):
  proc lv_spinbox_set_rollover*(obj: ptr lv_obj_t_570426883; b: bool): void {.
      cdecl, importc: "lv_spinbox_set_rollover".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_rollover" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_digit_format):
  proc lv_spinbox_set_digit_format*(obj: ptr lv_obj_t_570426883;
                                    digit_count: uint8;
                                    separator_position: uint8): void {.cdecl,
      importc: "lv_spinbox_set_digit_format".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_digit_format" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_step):
  proc lv_spinbox_set_step*(obj: ptr lv_obj_t_570426883; step: uint32): void {.
      cdecl, importc: "lv_spinbox_set_step".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_step" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_range):
  proc lv_spinbox_set_range*(obj: ptr lv_obj_t_570426883; range_min: int32;
                             range_max: int32): void {.cdecl,
      importc: "lv_spinbox_set_range".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_range" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_set_digit_step_direction):
  proc lv_spinbox_set_digit_step_direction*(obj: ptr lv_obj_t_570426883;
      direction: lv_dir_t_570426479): void {.cdecl,
      importc: "lv_spinbox_set_digit_step_direction".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_set_digit_step_direction" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_get_rollover):
  proc lv_spinbox_get_rollover*(obj: ptr lv_obj_t_570426883): bool {.cdecl,
      importc: "lv_spinbox_get_rollover".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_get_rollover" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_get_value):
  proc lv_spinbox_get_value*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_spinbox_get_value".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_get_value" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_get_step):
  proc lv_spinbox_get_step*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_spinbox_get_step".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_get_step" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_step_next):
  proc lv_spinbox_step_next*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_spinbox_step_next".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_step_next" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_step_prev):
  proc lv_spinbox_step_prev*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_spinbox_step_prev".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_step_prev" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_increment):
  proc lv_spinbox_increment*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_spinbox_increment".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_increment" &
        " already exists, not redeclaring")
when not declared(lv_spinbox_decrement):
  proc lv_spinbox_decrement*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_spinbox_decrement".}
else:
  static :
    hint("Declaration of " & "lv_spinbox_decrement" &
        " already exists, not redeclaring")
when not declared(lv_spinner_class):
  var lv_spinner_class* {.importc: "lv_spinner_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_spinner_class" &
        " already exists, not redeclaring")
when not declared(lv_spinner_create):
  proc lv_spinner_create*(parent: ptr lv_obj_t_570426883; time: uint32;
                          arc_length: uint32): ptr lv_obj_t_570426883 {.cdecl,
      importc: "lv_spinner_create".}
else:
  static :
    hint("Declaration of " & "lv_spinner_create" &
        " already exists, not redeclaring")
when not declared(lv_tabview_class):
  var lv_tabview_class* {.importc: "lv_tabview_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_tabview_class" &
        " already exists, not redeclaring")
when not declared(lv_tabview_create):
  proc lv_tabview_create*(parent: ptr lv_obj_t_570426883; tab_pos: lv_dir_t_570426479;
                          tab_size: lv_coord_t_570426467): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tabview_create".}
else:
  static :
    hint("Declaration of " & "lv_tabview_create" &
        " already exists, not redeclaring")
when not declared(lv_tabview_add_tab):
  proc lv_tabview_add_tab*(tv: ptr lv_obj_t_570426883; name: cstring): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tabview_add_tab".}
else:
  static :
    hint("Declaration of " & "lv_tabview_add_tab" &
        " already exists, not redeclaring")
when not declared(lv_tabview_rename_tab):
  proc lv_tabview_rename_tab*(obj: ptr lv_obj_t_570426883; tab_id: uint32;
                              new_name: cstring): void {.cdecl,
      importc: "lv_tabview_rename_tab".}
else:
  static :
    hint("Declaration of " & "lv_tabview_rename_tab" &
        " already exists, not redeclaring")
when not declared(lv_tabview_get_content):
  proc lv_tabview_get_content*(tv: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tabview_get_content".}
else:
  static :
    hint("Declaration of " & "lv_tabview_get_content" &
        " already exists, not redeclaring")
when not declared(lv_tabview_get_tab_btns):
  proc lv_tabview_get_tab_btns*(tv: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tabview_get_tab_btns".}
else:
  static :
    hint("Declaration of " & "lv_tabview_get_tab_btns" &
        " already exists, not redeclaring")
when not declared(lv_tabview_set_act):
  proc lv_tabview_set_act*(obj: ptr lv_obj_t_570426883; id: uint32;
                           anim_en: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_tabview_set_act".}
else:
  static :
    hint("Declaration of " & "lv_tabview_set_act" &
        " already exists, not redeclaring")
when not declared(lv_tabview_get_tab_act):
  proc lv_tabview_get_tab_act*(tv: ptr lv_obj_t_570426883): uint16 {.cdecl,
      importc: "lv_tabview_get_tab_act".}
else:
  static :
    hint("Declaration of " & "lv_tabview_get_tab_act" &
        " already exists, not redeclaring")
when not declared(lv_tileview_class):
  var lv_tileview_class* {.importc: "lv_tileview_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_tileview_class" &
        " already exists, not redeclaring")
when not declared(lv_tileview_tile_class):
  var lv_tileview_tile_class* {.importc: "lv_tileview_tile_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_tileview_tile_class" &
        " already exists, not redeclaring")
when not declared(lv_tileview_create):
  proc lv_tileview_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tileview_create".}
else:
  static :
    hint("Declaration of " & "lv_tileview_create" &
        " already exists, not redeclaring")
when not declared(lv_tileview_add_tile):
  proc lv_tileview_add_tile*(tv: ptr lv_obj_t_570426883; col_id: uint8;
                             row_id: uint8; dir: lv_dir_t_570426479): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tileview_add_tile".}
else:
  static :
    hint("Declaration of " & "lv_tileview_add_tile" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_tile):
  proc lv_obj_set_tile*(tv: ptr lv_obj_t_570426883; tile_obj: ptr lv_obj_t_570426883;
                        anim_en: lv_anim_enable_t_570426439): void {.cdecl,
      importc: "lv_obj_set_tile".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_tile" &
        " already exists, not redeclaring")
when not declared(lv_obj_set_tile_id):
  proc lv_obj_set_tile_id*(tv: ptr lv_obj_t_570426883; col_id: uint32;
                           row_id: uint32; anim_en: lv_anim_enable_t_570426439): void {.
      cdecl, importc: "lv_obj_set_tile_id".}
else:
  static :
    hint("Declaration of " & "lv_obj_set_tile_id" &
        " already exists, not redeclaring")
when not declared(lv_tileview_get_tile_act):
  proc lv_tileview_get_tile_act*(obj: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_tileview_get_tile_act".}
else:
  static :
    hint("Declaration of " & "lv_tileview_get_tile_act" &
        " already exists, not redeclaring")
when not declared(lv_win_class):
  var lv_win_class* {.importc: "lv_win_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_win_class" & " already exists, not redeclaring")
when not declared(lv_win_create):
  proc lv_win_create*(parent: ptr lv_obj_t_570426883; header_height: lv_coord_t_570426467): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_win_create".}
else:
  static :
    hint("Declaration of " & "lv_win_create" &
        " already exists, not redeclaring")
when not declared(lv_win_add_title):
  proc lv_win_add_title*(win: ptr lv_obj_t_570426883; txt: cstring): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_win_add_title".}
else:
  static :
    hint("Declaration of " & "lv_win_add_title" &
        " already exists, not redeclaring")
when not declared(lv_win_add_btn):
  proc lv_win_add_btn*(win: ptr lv_obj_t_570426883; icon: pointer;
                       btn_w: lv_coord_t_570426467): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_win_add_btn".}
else:
  static :
    hint("Declaration of " & "lv_win_add_btn" &
        " already exists, not redeclaring")
when not declared(lv_win_get_header):
  proc lv_win_get_header*(win: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_win_get_header".}
else:
  static :
    hint("Declaration of " & "lv_win_get_header" &
        " already exists, not redeclaring")
when not declared(lv_win_get_content):
  proc lv_win_get_content*(win: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_win_get_content".}
else:
  static :
    hint("Declaration of " & "lv_win_get_content" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_class):
  var lv_colorwheel_class* {.importc: "lv_colorwheel_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_colorwheel_class" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_create):
  proc lv_colorwheel_create*(parent: ptr lv_obj_t_570426883; knob_recolor: bool): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_colorwheel_create".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_create" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_set_hsv):
  proc lv_colorwheel_set_hsv*(obj: ptr lv_obj_t_570426883; hsv: lv_color_hsv_t_570426519): bool {.
      cdecl, importc: "lv_colorwheel_set_hsv".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_set_hsv" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_set_rgb):
  proc lv_colorwheel_set_rgb*(obj: ptr lv_obj_t_570426883; color: lv_color_t_570426405): bool {.
      cdecl, importc: "lv_colorwheel_set_rgb".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_set_rgb" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_set_mode):
  proc lv_colorwheel_set_mode*(obj: ptr lv_obj_t_570426883;
                               mode: lv_colorwheel_mode_t_570427159): void {.
      cdecl, importc: "lv_colorwheel_set_mode".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_set_mode" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_set_mode_fixed):
  proc lv_colorwheel_set_mode_fixed*(obj: ptr lv_obj_t_570426883; fixed: bool): void {.
      cdecl, importc: "lv_colorwheel_set_mode_fixed".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_set_mode_fixed" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_get_hsv):
  proc lv_colorwheel_get_hsv*(obj: ptr lv_obj_t_570426883): lv_color_hsv_t_570426519 {.
      cdecl, importc: "lv_colorwheel_get_hsv".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_get_hsv" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_get_rgb):
  proc lv_colorwheel_get_rgb*(obj: ptr lv_obj_t_570426883): lv_color_t_570426405 {.
      cdecl, importc: "lv_colorwheel_get_rgb".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_get_rgb" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_get_color_mode):
  proc lv_colorwheel_get_color_mode*(obj: ptr lv_obj_t_570426883): lv_colorwheel_mode_t_570427159 {.
      cdecl, importc: "lv_colorwheel_get_color_mode".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_get_color_mode" &
        " already exists, not redeclaring")
when not declared(lv_colorwheel_get_color_mode_fixed):
  proc lv_colorwheel_get_color_mode_fixed*(obj: ptr lv_obj_t_570426883): bool {.
      cdecl, importc: "lv_colorwheel_get_color_mode_fixed".}
else:
  static :
    hint("Declaration of " & "lv_colorwheel_get_color_mode_fixed" &
        " already exists, not redeclaring")
when not declared(lv_led_class):
  var lv_led_class* {.importc: "lv_led_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_led_class" & " already exists, not redeclaring")
when not declared(lv_led_create):
  proc lv_led_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_led_create".}
else:
  static :
    hint("Declaration of " & "lv_led_create" &
        " already exists, not redeclaring")
when not declared(lv_led_set_color):
  proc lv_led_set_color*(led: ptr lv_obj_t_570426883; color: lv_color_t_570426405): void {.
      cdecl, importc: "lv_led_set_color".}
else:
  static :
    hint("Declaration of " & "lv_led_set_color" &
        " already exists, not redeclaring")
when not declared(lv_led_set_brightness):
  proc lv_led_set_brightness*(led: ptr lv_obj_t_570426883; bright: uint8): void {.
      cdecl, importc: "lv_led_set_brightness".}
else:
  static :
    hint("Declaration of " & "lv_led_set_brightness" &
        " already exists, not redeclaring")
when not declared(lv_led_on):
  proc lv_led_on*(led: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_led_on".}
else:
  static :
    hint("Declaration of " & "lv_led_on" & " already exists, not redeclaring")
when not declared(lv_led_off):
  proc lv_led_off*(led: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_led_off".}
else:
  static :
    hint("Declaration of " & "lv_led_off" & " already exists, not redeclaring")
when not declared(lv_led_toggle):
  proc lv_led_toggle*(led: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_led_toggle".}
else:
  static :
    hint("Declaration of " & "lv_led_toggle" &
        " already exists, not redeclaring")
when not declared(lv_led_get_brightness):
  proc lv_led_get_brightness*(obj: ptr lv_obj_t_570426883): uint8 {.cdecl,
      importc: "lv_led_get_brightness".}
else:
  static :
    hint("Declaration of " & "lv_led_get_brightness" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_class):
  var lv_imgbtn_class* {.importc: "lv_imgbtn_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_imgbtn_class" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_create):
  proc lv_imgbtn_create*(parent: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_imgbtn_create".}
else:
  static :
    hint("Declaration of " & "lv_imgbtn_create" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_set_src):
  proc lv_imgbtn_set_src*(imgbtn: ptr lv_obj_t_570426883;
                          state: lv_imgbtn_state_t_570427175; src_left: pointer;
                          src_mid: pointer; src_right: pointer): void {.cdecl,
      importc: "lv_imgbtn_set_src".}
else:
  static :
    hint("Declaration of " & "lv_imgbtn_set_src" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_set_state):
  proc lv_imgbtn_set_state*(imgbtn: ptr lv_obj_t_570426883;
                            state: lv_imgbtn_state_t_570427175): void {.cdecl,
      importc: "lv_imgbtn_set_state".}
else:
  static :
    hint("Declaration of " & "lv_imgbtn_set_state" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_get_src_left):
  proc lv_imgbtn_get_src_left*(imgbtn: ptr lv_obj_t_570426883;
                               state: lv_imgbtn_state_t_570427175): pointer {.
      cdecl, importc: "lv_imgbtn_get_src_left".}
else:
  static :
    hint("Declaration of " & "lv_imgbtn_get_src_left" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_get_src_middle):
  proc lv_imgbtn_get_src_middle*(imgbtn: ptr lv_obj_t_570426883;
                                 state: lv_imgbtn_state_t_570427175): pointer {.
      cdecl, importc: "lv_imgbtn_get_src_middle".}
else:
  static :
    hint("Declaration of " & "lv_imgbtn_get_src_middle" &
        " already exists, not redeclaring")
when not declared(lv_imgbtn_get_src_right):
  proc lv_imgbtn_get_src_right*(imgbtn: ptr lv_obj_t_570426883;
                                state: lv_imgbtn_state_t_570427175): pointer {.
      cdecl, importc: "lv_imgbtn_get_src_right".}
else:
  static :
    hint("Declaration of " & "lv_imgbtn_get_src_right" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_class):
  var lv_spangroup_class* {.importc: "lv_spangroup_class".}: lv_obj_class_t_570426849
else:
  static :
    hint("Declaration of " & "lv_spangroup_class" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_create):
  proc lv_spangroup_create*(par: ptr lv_obj_t_570426883): ptr lv_obj_t_570426883 {.
      cdecl, importc: "lv_spangroup_create".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_create" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_new_span):
  proc lv_spangroup_new_span*(obj: ptr lv_obj_t_570426883): ptr lv_span_t_570427187 {.
      cdecl, importc: "lv_spangroup_new_span".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_new_span" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_del_span):
  proc lv_spangroup_del_span*(obj: ptr lv_obj_t_570426883; span: ptr lv_span_t_570427187): void {.
      cdecl, importc: "lv_spangroup_del_span".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_del_span" &
        " already exists, not redeclaring")
when not declared(lv_span_set_text):
  proc lv_span_set_text*(span: ptr lv_span_t_570427187; text: cstring): void {.
      cdecl, importc: "lv_span_set_text".}
else:
  static :
    hint("Declaration of " & "lv_span_set_text" &
        " already exists, not redeclaring")
when not declared(lv_span_set_text_static):
  proc lv_span_set_text_static*(span: ptr lv_span_t_570427187; text: cstring): void {.
      cdecl, importc: "lv_span_set_text_static".}
else:
  static :
    hint("Declaration of " & "lv_span_set_text_static" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_set_align):
  proc lv_spangroup_set_align*(obj: ptr lv_obj_t_570426883;
                               align: lv_text_align_t_570426537): void {.cdecl,
      importc: "lv_spangroup_set_align".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_set_align" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_set_overflow):
  proc lv_spangroup_set_overflow*(obj: ptr lv_obj_t_570426883;
                                  overflow: lv_span_overflow_t_570427181): void {.
      cdecl, importc: "lv_spangroup_set_overflow".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_set_overflow" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_set_indent):
  proc lv_spangroup_set_indent*(obj: ptr lv_obj_t_570426883; indent: lv_coord_t_570426467): void {.
      cdecl, importc: "lv_spangroup_set_indent".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_set_indent" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_set_mode):
  proc lv_spangroup_set_mode*(obj: ptr lv_obj_t_570426883; mode: lv_span_mode_t_570427183): void {.
      cdecl, importc: "lv_spangroup_set_mode".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_set_mode" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_set_lines):
  proc lv_spangroup_set_lines*(obj: ptr lv_obj_t_570426883; lines: int32): void {.
      cdecl, importc: "lv_spangroup_set_lines".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_set_lines" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_child):
  proc lv_spangroup_get_child*(obj: ptr lv_obj_t_570426883; id: int32): ptr lv_span_t_570427187 {.
      cdecl, importc: "lv_spangroup_get_child".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_child" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_child_cnt):
  proc lv_spangroup_get_child_cnt*(obj: ptr lv_obj_t_570426883): uint32 {.cdecl,
      importc: "lv_spangroup_get_child_cnt".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_child_cnt" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_align):
  proc lv_spangroup_get_align*(obj: ptr lv_obj_t_570426883): lv_text_align_t_570426537 {.
      cdecl, importc: "lv_spangroup_get_align".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_align" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_overflow):
  proc lv_spangroup_get_overflow*(obj: ptr lv_obj_t_570426883): lv_span_overflow_t_570427181 {.
      cdecl, importc: "lv_spangroup_get_overflow".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_overflow" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_indent):
  proc lv_spangroup_get_indent*(obj: ptr lv_obj_t_570426883): lv_coord_t_570426467 {.
      cdecl, importc: "lv_spangroup_get_indent".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_indent" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_mode):
  proc lv_spangroup_get_mode*(obj: ptr lv_obj_t_570426883): lv_span_mode_t_570427183 {.
      cdecl, importc: "lv_spangroup_get_mode".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_mode" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_lines):
  proc lv_spangroup_get_lines*(obj: ptr lv_obj_t_570426883): int32 {.cdecl,
      importc: "lv_spangroup_get_lines".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_lines" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_max_line_h):
  proc lv_spangroup_get_max_line_h*(obj: ptr lv_obj_t_570426883): lv_coord_t_570426467 {.
      cdecl, importc: "lv_spangroup_get_max_line_h".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_max_line_h" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_expand_width):
  proc lv_spangroup_get_expand_width*(obj: ptr lv_obj_t_570426883;
                                      max_width: uint32): uint32 {.cdecl,
      importc: "lv_spangroup_get_expand_width".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_expand_width" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_get_expand_height):
  proc lv_spangroup_get_expand_height*(obj: ptr lv_obj_t_570426883;
                                       width: lv_coord_t_570426467): lv_coord_t_570426467 {.
      cdecl, importc: "lv_spangroup_get_expand_height".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_get_expand_height" &
        " already exists, not redeclaring")
when not declared(lv_spangroup_refr_mode):
  proc lv_spangroup_refr_mode*(obj: ptr lv_obj_t_570426883): void {.cdecl,
      importc: "lv_spangroup_refr_mode".}
else:
  static :
    hint("Declaration of " & "lv_spangroup_refr_mode" &
        " already exists, not redeclaring")
when not declared(lv_extra_init):
  proc lv_extra_init*(): void {.cdecl, importc: "lv_extra_init".}
else:
  static :
    hint("Declaration of " & "lv_extra_init" &
        " already exists, not redeclaring")