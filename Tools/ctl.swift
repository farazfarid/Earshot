import CoreAudio
import Foundation
let c = AudioObjectID(Int(CommandLine.arguments[1])!)
for sel: AudioObjectPropertySelector in [kAudioObjectPropertyBaseClass, kAudioObjectPropertyClass, kAudioControlPropertyScope, kAudioControlPropertyElement, kAudioLevelControlPropertyScalarValue, kAudioLevelControlPropertyDecibelValue, kAudioBooleanControlPropertyValue, kAudioSelectorControlPropertyCurrentItem] {
  var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
  guard AudioObjectHasProperty(c, &a) else { continue }
  var v: UInt32 = 0; var f: Float32 = 0; var s = UInt32(4)
  if sel == kAudioLevelControlPropertyScalarValue || sel == kAudioLevelControlPropertyDecibelValue { AudioObjectGetPropertyData(c, &a, 0, nil, &s, &f); print(String(format:"%08x", sel), f) }
  else { AudioObjectGetPropertyData(c, &a, 0, nil, &s, &v); let cc = String(bytes:[24,16,8,0].map{UInt8((v >> $0) & 0xff)}, encoding:.ascii) ?? ""; print(String(format:"%08x", sel), v, cc) }
}
var n: Unmanaged<CFString>?; var a = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0); var s = UInt32(8)
if AudioObjectGetPropertyData(c, &a, 0, nil, &s, &n) == noErr { print("name", n!.takeRetainedValue()) }
