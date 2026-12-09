// Earshot – real-time DSP (C).
//
// Everything in here that runs on an audio IO thread is allocation-free and lock-free.
// Parameters travel from the UI thread to the audio thread through a seqlock: the writer never
// blocks, the reader keeps its previous copy if it catches the writer mid-update.
//
// SPDX-License-Identifier: MIT
#ifndef ES_DSP_H
#define ES_DSP_H

#include <CoreAudio/CoreAudio.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Only the IOProc entry points carry nullability (they must match AudioDeviceIOProc).
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-completeness"

#define ES_EQ_BANDS 10

// MARK: - Microphone chain

typedef struct {
    int32_t bypass;              // A/B: 1 = unprocessed (input gain only), same latency, crossfaded
    float inputGainDB;           // -12 … +40
    int32_t hpfOn;   float hpfHz;            // high-pass (4th-order Butterworth), 40 … 200 Hz
    int32_t nsOn;    float nsStrength;       // RNNoise, 0 … 1 (wet/dry)
    int32_t gateOn;  float gateThresholdDB;  // expander below threshold (dBFS)
                     float gateRangeDB;      // max attenuation, e.g. 30
                     int32_t gateUseVAD;     // keep open while RNNoise detects voice
    int32_t agcOn;   float agcTargetDB;      // speech level target (dBFS RMS), e.g. -20
                     float agcMaxGainDB;     // e.g. 18
    int32_t compOn;  float compThresholdDB, compRatio, compAttackMs, compReleaseMs, compMakeupDB;
    int32_t deessOn; float deessFreqHz, deessThresholdDB, deessMaxReductionDB;
    int32_t eqOn;    float eqLowHz, eqLowDB;          // low shelf (warmth / proximity)
                     float eqPresenceHz, eqPresenceDB;// peaking, Q 0.9
                     float eqAirHz, eqAirDB;          // high shelf
    int32_t limiterOn; float limiterCeilingDB;
    float outputGainDB;
} es_mic_params;

typedef struct {
    float inPeak, inRms;         // linear, after input gain
    float outPeak, outRms;
    float vad;                   // 0 … 1
    float gateDB, agcDB, compDB, deessDB, limDB;   // gain change in dB (<= 0 except agc)
    float voiceDB;               // learned own-voice level (50 ms RMS peak, dBFS); persist it
    uint32_t blocks;             // increments per processed block (liveness)
    // Cumulative statistics since creation (monotonic; the UI works with differences).
    double totFrames;            // frames processed
    double voiceFrames;          // frames in blocks where the own voice was active
    double pauseFrames;          // frames in blocks without any voice
    double pauseInSq, pauseOutSq;// summed squares in pauses: in (after input gain) and out → noise removed
    double voiceOutSq;           // summed squares of the output while talking → voice level sent
    double limFrames;            // frames in blocks where the limiter reduced gain by > 0.5 dB
} es_mic_meters;

typedef struct es_mic_chain es_mic_chain;

/// `rnnoiseModel` / `modelLength`: RNNoise weights blob (kept alive by the caller); NULL disables NS.
es_mic_chain *es_mic_create(double sampleRate, const void *rnnoiseModel, int modelLength);
void es_mic_destroy(es_mic_chain *c);
void es_mic_set_params(es_mic_chain *c, const es_mic_params *p);   // any thread, never blocks
void es_mic_default_params(es_mic_params *p);
/// Mono in place. Real-time safe. `sidetoneTap` (optional, `frames` long) receives the
/// low-latency signal (after input gain + HPF), used for sidetone in "direct" mode.
void es_mic_process(es_mic_chain *c, float *buf, uint32_t frames, float *sidetoneTap);
void es_mic_get_meters(es_mic_chain *c, es_mic_meters *out);       // any thread
/// Restores the learned own-voice level (from a previous session), so the gate/AGC are calibrated at once.
void es_mic_set_voice_level(es_mic_chain *c, float db);
uint32_t es_mic_latency(es_mic_chain *c);                          // frames, current settings
void es_mic_reset(es_mic_chain *c);                                // not while processing

// MARK: - Headphone chain

typedef struct {
    float preampDB;                      // -24 … +12
    int32_t eqOn; float eqGainsDB[ES_EQ_BANDS];   // 31, 62, 125, 250, 500, 1k, 2k, 4k, 8k, 16k Hz
    int32_t crossfeedOn; float crossfeedFeedDB;   // 3 … 12 dB (cross is this much below direct), cut fixed ~700 Hz
                         float crossfeedCutHz;
    float balance;                       // -1 (left) … +1 (right)
    int32_t mono;
    int32_t limiterOn; float limiterCeilingDB;
    int32_t sidetoneOn; float sidetoneGainDB;     // -40 … +6
} es_out_params;

typedef struct {
    float outPeakL, outPeakR;
    float limDB;
    float sidetonePeak;
    uint32_t blocks;
    uint32_t sidetoneUnderruns;
    // Cumulative statistics since creation (monotonic).
    double totFrames;            // frames processed
    double sumSq;                // summed squares of the output, (L² + R²) / 2
    double audibleFrames;        // frames in blocks above -60 dBFS RMS (something is playing)
    double loudFrames;           // frames in blocks above -12 dBFS RMS
    double limFrames;            // frames in blocks where the limiter reduced gain by > 0.5 dB
} es_out_meters;

typedef struct es_out_chain es_out_chain;
es_out_chain *es_out_create(double sampleRate);
void es_out_destroy(es_out_chain *c);
void es_out_set_params(es_out_chain *c, const es_out_params *p);
void es_out_default_params(es_out_params *p);
/// Interleaved stereo in place. `sidetone` (optional): mono, `frames` long, added before the limiter.
void es_out_process(es_out_chain *c, float *buf, uint32_t frames, const float *sidetone);
void es_out_get_meters(es_out_chain *c, es_out_meters *out);
/// Magnitude response of the current EQ (+ preamp) in dB at `hz`, for drawing the curve (UI thread).
float es_out_eq_response_db(const es_out_params *p, double sampleRate, double hz);
extern const float es_eq_frequencies[ES_EQ_BANDS];

// MARK: - Engine: both bridges, sidetone ring, test recorder

typedef enum { ES_SIDETONE_DIRECT = 0, ES_SIDETONE_PROCESSED = 1 } es_sidetone_source;

typedef struct es_engine es_engine;
es_engine *es_engine_create(const void *rnnoiseModel, int modelLength);
void es_engine_destroy(es_engine *e);
es_mic_chain *es_engine_mic(es_engine *e);
es_out_chain *es_engine_out(es_engine *e);
/// Rebuilds the chains for new rates. Call only while both IOProcs are stopped.
void es_engine_configure(es_engine *e, double outRate, double micRate);
void es_engine_set_sidetone_source(es_engine *e, es_sidetone_source s);
/// Sidetone on/off (the gain lives in es_out_params.sidetoneGainDB).
void es_engine_set_sidetone_enabled(es_engine *e, int on);

/// IOProc for the headphone aggregate: input = hidden "Bridge Out" (2 ch), output = adapter (2 ch).
OSStatus es_out_ioproc(AudioObjectID dev, const AudioTimeStamp *_Nonnull now, const AudioBufferList *_Nonnull in,
                       const AudioTimeStamp *_Nonnull inTime, AudioBufferList *_Nonnull out, const AudioTimeStamp *_Nonnull outTime, void *_Nullable ctx);
/// IOProc for the mic aggregate: input = adapter mic (1 ch), output = hidden "Mic Bridge" (1 ch).
OSStatus es_mic_ioproc(AudioObjectID dev, const AudioTimeStamp *_Nonnull now, const AudioBufferList *_Nonnull in,
                       const AudioTimeStamp *_Nonnull inTime, AudioBufferList *_Nonnull out, const AudioTimeStamp *_Nonnull outTime, void *_Nullable ctx);

/// Test recorder (A/B): caller owns both buffers (`capacity` frames each). Real-time thread fills them.
void es_engine_record_start(es_engine *e, float *raw, float *processed, uint32_t capacity);
uint32_t es_engine_record_frames(es_engine *e);   // frames written so far
void es_engine_record_stop(es_engine *e);

// MARK: - Offline helpers (tests, CLI)
/// Runs a whole mono buffer through a fresh mic chain in blocks of `block` frames. Output is
/// latency-compensated (same length, aligned with the input).
void es_mic_process_offline(const es_mic_params *p, double rate, const void *model, int modelLength,
                            const float *in, float *out, uint32_t frames, uint32_t block);

#pragma clang diagnostic pop

#ifdef __cplusplus
}
#endif
#endif
