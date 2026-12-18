// The tuner's AUv3 extension (TUNER.md): its principal class, which makes the
// audio unit (TunerKit's TunerAudioUnit).

import AudioToolbox
import TunerKit

/// The extension's principal class (Info.plist): it makes the audio unit.
@objc(TunerFactory)
public final class TunerFactory: NSObject, AUAudioUnitFactory {
  public func beginRequest(with context: NSExtensionContext) {}

  public func createAudioUnit(with desc: AudioComponentDescription) throws -> AUAudioUnit {
    try TunerAudioUnit(componentDescription: desc, options: [])
  }
}
