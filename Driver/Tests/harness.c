// In-process test for Earshot.driver: loads the built bundle with a fake coreaudiod host
// (no installation, no admin rights) and checks the object model, sample rates, volume/mute and
// a bit-exact loopback through both pairs.
// Build + run: scripts/test.sh
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreAudio/AudioHardware.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static AudioServerPlugInDriverRef gDrv;
static int gFailures = 0;
static CFMutableDictionaryRef gStorage;

#define CHECK(cond, ...) do { if (cond) { printf("  ok    "); } else { printf("  FAIL  "); gFailures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

// MARK: fake host
static OSStatus H_PropertiesChanged(AudioServerPlugInHostRef h, AudioObjectID o, UInt32 n, const AudioObjectPropertyAddress *a) { (void)h; (void)o; (void)n; (void)a; return 0; }
static OSStatus H_Copy(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef *out) {
    (void)h; CFPropertyListRef v = CFDictionaryGetValue(gStorage, k);
    if (!v) { *out = NULL; return kAudioHardwareUnknownPropertyError; }
    *out = CFRetain(v); return 0;
}
static OSStatus H_Write(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef v) { (void)h; CFDictionarySetValue(gStorage, k, v); return 0; }
static OSStatus H_Delete(AudioServerPlugInHostRef h, CFStringRef k) { (void)h; CFDictionaryRemoveValue(gStorage, k); return 0; }
static OSStatus H_RequestConfig(AudioServerPlugInHostRef h, AudioObjectID dev, UInt64 action, void *info) {
    (void)h; // coreaudiod would stop IO first; the harness applies the change right away.
    return (*gDrv)->PerformDeviceConfigurationChange(gDrv, dev, action, info);
}
static AudioServerPlugInHostInterface gHost = { H_PropertiesChanged, H_Copy, H_Write, H_Delete, H_RequestConfig };

// MARK: helpers
static OSStatus getProp(AudioObjectID o, AudioObjectPropertySelector sel, AudioObjectPropertyScope sc, void *out, UInt32 size) {
    AudioObjectPropertyAddress a = { sel, sc ? sc : kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    UInt32 got = 0;
    return (*gDrv)->GetPropertyData(gDrv, o, 0, &a, 0, NULL, size, &got, out);
}
static OSStatus setProp(AudioObjectID o, AudioObjectPropertySelector sel, const void *in, UInt32 size) {
    AudioObjectPropertyAddress a = { sel, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    return (*gDrv)->SetPropertyData(gDrv, o, 0, &a, 0, NULL, size, in);
}
static OSStatus setPropAs(pid_t pid, AudioObjectID o, AudioObjectPropertySelector sel, const void *in, UInt32 size) {
    AudioObjectPropertyAddress a = { sel, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    return (*gDrv)->SetPropertyData(gDrv, o, pid, &a, 0, NULL, size, in);
}
static UInt32 getSize(AudioObjectID o, AudioObjectPropertySelector sel, AudioObjectPropertyScope sc) {
    AudioObjectPropertyAddress a = { sel, sc, kAudioObjectPropertyElementMain };
    UInt32 s = 0; (*gDrv)->GetPropertyDataSize(gDrv, o, 0, &a, 0, NULL, &s); return s;
}
static AudioObjectID deviceForUID(const char *uid) {
    CFStringRef s = CFStringCreateWithCString(NULL, uid, kCFStringEncodingUTF8);
    AudioObjectPropertyAddress a = { kAudioPlugInPropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    AudioObjectID id = 0; UInt32 got = 0;
    (*gDrv)->GetPropertyData(gDrv, kAudioObjectPlugInObject, 0, &a, sizeof(s), &s, sizeof(id), &got, &id);
    CFRelease(s); return id;
}
static void nameOf(AudioObjectID o, char *buf, size_t n) {
    CFStringRef s = NULL; buf[0] = 0;
    if (getProp(o, kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, &s, sizeof(s)) == 0 && s) { CFStringGetCString(s, buf, (CFIndex)n, kCFStringEncodingUTF8); CFRelease(s); }
}
static AudioObjectID firstControl(AudioObjectID dev, AudioClassID cls) {
    AudioObjectID ids[8] = {0}; AudioObjectPropertyAddress a = { kAudioObjectPropertyControlList, kAudioObjectPropertyScopeGlobal, 0 };
    UInt32 got = 0; (*gDrv)->GetPropertyData(gDrv, dev, 0, &a, 0, NULL, sizeof(ids), &got, ids);
    for (UInt32 i = 0; i < got / sizeof(AudioObjectID); i++) { AudioClassID c = 0; getProp(ids[i], kAudioObjectPropertyClass, 0, &c, sizeof(c)); if (c == cls) return ids[i]; }
    return 0;
}

// Runs IO cycles: writer device writes a test signal, reader device reads it back at the same sample
// times. Returns the max |read - expected*gain| over all samples after the first cycle.
static double loopback(AudioObjectID writer, AudioObjectID reader, UInt32 ch, double expectGain, double *outRms) {
    enum { kFrames = 512, kCycles = 40 };
    AudioStreamID ws = 0, rs = 0;
    getProp(writer, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeGlobal, &ws, sizeof(ws));
    getProp(reader, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeGlobal, &rs, sizeof(rs));
    (*gDrv)->StartIO(gDrv, writer, 1); (*gDrv)->StartIO(gDrv, reader, 2);
    static float wbuf[kFrames * 2], rbuf[kFrames * 2];
    double maxErr = 0, sumSq = 0; long n = 0;
    for (int c = 0; c < kCycles; c++) {
        AudioServerPlugInIOCycleInfo cyc; memset(&cyc, 0, sizeof(cyc));
        double t = 1000.0 + c * kFrames;   // arbitrary start, contiguous cycles
        cyc.mOutputTime.mSampleTime = t; cyc.mInputTime.mSampleTime = t;
        for (UInt32 f = 0; f < kFrames; f++) for (UInt32 k = 0; k < ch; k++)
            wbuf[f * ch + k] = 0.5f * (float)sin(2 * M_PI * 997.0 * (t + f) / 48000.0 + k);
        (*gDrv)->DoIOOperation(gDrv, writer, ws, 1, kAudioServerPlugInIOOperationWriteMix, kFrames, &cyc, wbuf, NULL);
        (*gDrv)->DoIOOperation(gDrv, reader, rs, 2, kAudioServerPlugInIOOperationReadInput, kFrames, &cyc, rbuf, NULL);
        for (UInt32 i = 0; i < kFrames * ch; i++) {
            double e = fabs(rbuf[i] - wbuf[i] * expectGain);
            if (e > maxErr) maxErr = e;
            sumSq += (double)rbuf[i] * rbuf[i]; n++;
        }
    }
    (*gDrv)->StopIO(gDrv, writer, 1); (*gDrv)->StopIO(gDrv, reader, 2);
    *outRms = sqrt(sumSq / (double)n);
    return maxErr;
}

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1] : "build/drivers/Earshot.driver";
    gStorage = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, (CFIndex)strlen(path), true);
    CFPlugInRef plugin = CFPlugInCreate(NULL, url);
    if (!plugin) { printf("FAIL: cannot load %s\n", path); return 1; }
    CFArrayRef factories = CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID, plugin);
    printf("driver: %s\n", path);
    CHECK(factories && CFArrayGetCount(factories) == 1, "one factory for the AudioServerPlugIn type");
    if (!factories || CFArrayGetCount(factories) == 0) return 1;
    void *iunk = CFPlugInInstanceCreate(NULL, (CFUUIDRef)CFArrayGetValueAtIndex(factories, 0), kAudioServerPlugInTypeUUID);
    CHECK(iunk != NULL, "factory returns an instance");
    IUnknownVTbl **unk = (IUnknownVTbl **)iunk;
    (*unk)->QueryInterface(unk, CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID), (LPVOID *)&gDrv);
    CHECK(gDrv != NULL, "QueryInterface(driver interface)");
    AudioServerPlugInHostInterface *hp = &gHost;
    CHECK((*gDrv)->Initialize(gDrv, (AudioServerPlugInHostRef)hp) == 0, "Initialize");

    UInt32 devSize = getSize(kAudioObjectPlugInObject, kAudioPlugInPropertyDeviceList, kAudioObjectPropertyScopeGlobal);
    CHECK(devSize == 4 * sizeof(AudioObjectID), "plug-in publishes 4 devices (%u bytes)", devSize);

    AudioObjectID out = deviceForUID("com.farazfarid.earshot.output");
    AudioObjectID outBridge = deviceForUID("com.farazfarid.earshot.output.bridge");
    AudioObjectID mic = deviceForUID("com.farazfarid.earshot.mic");
    AudioObjectID micBridge = deviceForUID("com.farazfarid.earshot.mic.bridge");
    CHECK(out && outBridge && mic && micBridge, "all four UIDs resolve");
    char name[128];
    nameOf(out, name, sizeof name); CHECK(strcmp(name, "Earshot") == 0, "output name \"%s\"", name);
    nameOf(mic, name, sizeof name); CHECK(strcmp(name, "Earshot Mic") == 0, "mic name \"%s\"", name);
    UInt32 hidden = 9;
    getProp(outBridge, kAudioDevicePropertyIsHidden, 0, &hidden, 4); CHECK(hidden == 1, "output bridge is hidden");
    getProp(out, kAudioDevicePropertyIsHidden, 0, &hidden, 4); CHECK(hidden == 0, "output is visible");
    UInt32 canDef = 0; getProp(mic, kAudioDevicePropertyDeviceCanBeDefaultDevice, 0, &canDef, 4); CHECK(canDef == 1, "mic can be default");

    CHECK(getSize(out, kAudioDevicePropertyAvailableNominalSampleRates, 0) == 2 * sizeof(AudioValueRange), "output offers 2 rates (44.1/48 kHz)");
    CHECK(getSize(mic, kAudioDevicePropertyAvailableNominalSampleRates, 0) == 1 * sizeof(AudioValueRange), "mic offers 1 rate (48 kHz)");
    Float64 r = 44100; CHECK(setProp(out, kAudioDevicePropertyNominalSampleRate, &r, 8) == 0, "set output 44.1 kHz");
    Float64 got = 0; getProp(outBridge, kAudioDevicePropertyNominalSampleRate, 0, &got, 8); CHECK(got == 44100, "bridge follows its pair (%.0f)", got);
    r = 96000; CHECK(setProp(out, kAudioDevicePropertyNominalSampleRate, &r, 8) != 0, "96 kHz rejected (adapter max 48 kHz)");
    r = 44100; CHECK(setProp(mic, kAudioDevicePropertyNominalSampleRate, &r, 8) != 0, "mic rejects 44.1 kHz");
    r = 48000; setProp(out, kAudioDevicePropertyNominalSampleRate, &r, 8);

    AudioStreamID st = 0; AudioStreamBasicDescription f; getProp(out, kAudioDevicePropertyStreams, 0, &st, 4);
    getProp(st, kAudioStreamPropertyVirtualFormat, 0, &f, sizeof f);
    CHECK(f.mChannelsPerFrame == 2 && f.mBitsPerChannel == 32 && (f.mFormatFlags & kAudioFormatFlagIsFloat), "output stream: 2 ch float32");
    getProp(mic, kAudioDevicePropertyStreams, 0, &st, 4); getProp(st, kAudioStreamPropertyVirtualFormat, 0, &f, sizeof f);
    CHECK(f.mChannelsPerFrame == 1 && f.mSampleRate == 48000, "mic stream: 1 ch 48 kHz");

    AudioObjectID outVol = firstControl(out, kAudioVolumeControlClassID), outMute = firstControl(out, kAudioMuteControlClassID);
    AudioObjectID micVol = firstControl(mic, kAudioVolumeControlClassID), micMute = firstControl(mic, kAudioMuteControlClassID);
    CHECK(outVol && outMute && micVol && micMute, "volume + mute controls on both visible devices");
    CHECK(!firstControl(outBridge, kAudioVolumeControlClassID), "no controls on hidden bridges");

    double rms, err;
    struct { const char *label; AudioObjectID w, r, vol, mute; UInt32 ch; } pairs[2] = {
        { "headphone pair", out, outBridge, outVol, outMute, 2 }, { "mic pair", micBridge, mic, micVol, micMute, 1 } };
    for (int p = 0; p < 2; p++) {
        Float32 v = 1; UInt32 m = 0;
        setProp(pairs[p].vol, kAudioLevelControlPropertyScalarValue, &v, 4); setProp(pairs[p].mute, kAudioBooleanControlPropertyValue, &m, 4);
        err = loopback(pairs[p].w, pairs[p].r, pairs[p].ch, 1.0, &rms);
        CHECK(err < 1e-6, "%s: bit-exact loopback at 100%% (max err %.2g, rms %.3f)", pairs[p].label, err, rms);
        v = 0.5f; setProp(pairs[p].vol, kAudioLevelControlPropertyScalarValue, &v, 4);
        err = loopback(pairs[p].w, pairs[p].r, pairs[p].ch, 0.125, &rms);
        CHECK(err < 1e-6, "%s: 50%% volume = 0.125 gain (cubic curve) (max err %.2g)", pairs[p].label, err);
        Float32 db = 0; getProp(pairs[p].vol, kAudioLevelControlPropertyDecibelValue, 0, &db, 4);
        CHECK(fabs(db - (-18.06)) < 0.05, "%s: 50%% reads as %.2f dB", pairs[p].label, db);
        m = 1; setProp(pairs[p].mute, kAudioBooleanControlPropertyValue, &m, 4);
        err = loopback(pairs[p].w, pairs[p].r, pairs[p].ch, 0.0, &rms);
        CHECK(err < 1e-9 && rms == 0, "%s: mute gives digital silence", pairs[p].label);
        m = 0; setProp(pairs[p].mute, kAudioBooleanControlPropertyValue, &m, 4);
    }
    {   // Screen Sharing guard: another process re-muting right after an unmute is ignored, the user still can mute.
        UInt32 m = 0, got = 1;
        setPropAs(1111, outMute, kAudioBooleanControlPropertyValue, &m, 4);
        m = 1; setPropAs(2222, outMute, kAudioBooleanControlPropertyValue, &m, 4);
        getProp(outMute, kAudioBooleanControlPropertyValue, 0, &got, 4);
        CHECK(got == 0, "output: instant re-mute by another process is ignored");
        setPropAs(2222, outMute, kAudioBooleanControlPropertyValue, &m, 4);
        getProp(outMute, kAudioBooleanControlPropertyValue, 0, &got, 4);
        CHECK(got == 0, "output: that process stays ignored");
        setPropAs(1111, outMute, kAudioBooleanControlPropertyValue, &m, 4);
        getProp(outMute, kAudioBooleanControlPropertyValue, 0, &got, 4);
        CHECK(got == 1, "output: the user can still mute");
        m = 0; setPropAs(1111, outMute, kAudioBooleanControlPropertyValue, &m, 4);
        m = 1; setPropAs(3333, micMute, kAudioBooleanControlPropertyValue, &m, 4);
        getProp(micMute, kAudioBooleanControlPropertyValue, 0, &got, 4);
        CHECK(got == 1, "mic mute is not affected by the guard");
        m = 0; setProp(micMute, kAudioBooleanControlPropertyValue, &m, 4);
    }
    CHECK(CFDictionaryGetCount(gStorage) >= 4, "volume/mute persisted to host storage (%ld keys)", CFDictionaryGetCount(gStorage));

    // A reader that runs ahead of the writer must get silence, not stale ring data.
    AudioStreamID rs = 0; getProp(outBridge, kAudioDevicePropertyStreams, 0, &rs, 4);
    (*gDrv)->StartIO(gDrv, outBridge, 3);
    static float buf[1024]; for (int i = 0; i < 1024; i++) buf[i] = 9;
    AudioServerPlugInIOCycleInfo cyc; memset(&cyc, 0, sizeof cyc); cyc.mInputTime.mSampleTime = 1e7;
    (*gDrv)->DoIOOperation(gDrv, outBridge, rs, 3, kAudioServerPlugInIOOperationReadInput, 512, &cyc, buf, NULL);
    int silent = 1; for (int i = 0; i < 1024; i++) if (buf[i] != 0) silent = 0;
    CHECK(silent, "reading unwritten ring range yields silence");
    (*gDrv)->StopIO(gDrv, outBridge, 3);

    printf(gFailures ? "RESULT: %d FAILED\n" : "RESULT: OK\n", gFailures);
    return gFailures ? 1 : 0;
}
