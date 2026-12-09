// Earshot – real-time DSP. See es_dsp.h.
// SPDX-License-Identifier: MIT
#include "es_dsp.h"
#include "rnnoise.h"

#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#define NS_FRAME 480                 // RNNoise frame: 10 ms at 48 kHz
#define LIM_MAX 256                  // max limiter look-ahead (frames)
#define NS_LATENCY (3 * NS_FRAME)   // FIFO frame + RNNoise 0.2's own two-frame delay (overlap-add + conv look-ahead), measured
#define DELAY_MAX (NS_LATENCY + LIM_MAX + 8)
#define SCRATCH 4096                 // max frames per processing call (larger callbacks are chunked)
#define RING 16384                   // sidetone ring (power of two)

static inline float db2lin(float db) { return powf(10.0f, db / 20.0f); }
static inline float lin2db(float x) { return x > 1e-9f ? 20.0f * log10f(x) : -180.0f; }
static inline float pow2db(float p) { return p > 1e-18f ? 10.0f * log10f(p) : -180.0f; }
static inline float clampf(float x, float lo, float hi) { return x < lo ? lo : (x > hi ? hi : x); }
/// One-pole smoothing coefficient for a time constant in ms.
static inline float tc(double fs, float ms) { return ms <= 0 ? 1.0f : 1.0f - expf(-1.0f / (float)(fs * ms * 0.001)); }

// MARK: - Seqlock

typedef struct { _Atomic uint32_t seq; } seqlock;
static void seq_write(seqlock *s, void *dst, const void *src, size_t n) {
    uint32_t v = atomic_load_explicit(&s->seq, memory_order_relaxed);
    atomic_store_explicit(&s->seq, v + 1, memory_order_relaxed);
    atomic_thread_fence(memory_order_release);
    memcpy(dst, src, n);
    atomic_thread_fence(memory_order_release);
    atomic_store_explicit(&s->seq, v + 2, memory_order_release);
}
/// Copies `src` to `dst` if it changed since `*last` and was not being written. Returns true on update.
static bool seq_read(seqlock *s, uint32_t *last, void *dst, const void *src, void *tmp, size_t n) {
    uint32_t a = atomic_load_explicit(&s->seq, memory_order_acquire);
    if (a == *last || (a & 1)) return false;
    memcpy(tmp, src, n);
    atomic_thread_fence(memory_order_acquire);
    if (atomic_load_explicit(&s->seq, memory_order_relaxed) != a) return false;
    memcpy(dst, tmp, n);
    *last = a;
    return true;
}

// MARK: - Biquads (RBJ cookbook, transposed direct form II)

typedef struct { float b0, b1, b2, a1, a2; } bq_coef;
typedef struct { float z1, z2; } bq_state;
static const bq_coef BQ_IDENT = { 1, 0, 0, 0, 0 };

static inline float bq_run(const bq_coef *c, bq_state *s, float x) {
    float y = c->b0 * x + s->z1;
    s->z1 = c->b1 * x - c->a1 * y + s->z2;
    s->z2 = c->b2 * x - c->a2 * y;
    return y;
}
static inline void bq_flush(bq_state *s) {
    if (fabsf(s->z1) < 1e-20f) s->z1 = 0;
    if (fabsf(s->z2) < 1e-20f) s->z2 = 0;
}
static bq_coef bq_norm(double b0, double b1, double b2, double a0, double a1, double a2) {
    return (bq_coef){ (float)(b0 / a0), (float)(b1 / a0), (float)(b2 / a0), (float)(a1 / a0), (float)(a2 / a0) };
}
static double clampHz(double fs, double hz) { return hz < 10 ? 10 : (hz > fs * 0.45 ? fs * 0.45 : hz); }

static bq_coef bq_highpass(double fs, double hz, double q) {
    double w = 2 * M_PI * clampHz(fs, hz) / fs, cw = cos(w), al = sin(w) / (2 * q);
    return bq_norm((1 + cw) / 2, -(1 + cw), (1 + cw) / 2, 1 + al, -2 * cw, 1 - al);
}
static bq_coef bq_bandpass(double fs, double hz, double q) {   // 0 dB peak gain
    double w = 2 * M_PI * clampHz(fs, hz) / fs, cw = cos(w), al = sin(w) / (2 * q);
    return bq_norm(al, 0, -al, 1 + al, -2 * cw, 1 - al);
}
static bq_coef bq_peak(double fs, double hz, double q, double db) {
    if (fabs(db) < 0.01) return BQ_IDENT;
    double A = pow(10, db / 40), w = 2 * M_PI * clampHz(fs, hz) / fs, cw = cos(w), al = sin(w) / (2 * q);
    return bq_norm(1 + al * A, -2 * cw, 1 - al * A, 1 + al / A, -2 * cw, 1 - al / A);
}
static bq_coef bq_shelf(double fs, double hz, double db, bool high) {
    if (fabs(db) < 0.01) return BQ_IDENT;
    double A = pow(10, db / 40), w = 2 * M_PI * clampHz(fs, hz) / fs, cw = cos(w), sw = sin(w);
    double al = sw / 2 * sqrt(2.0);   // shelf slope S = 1
    double sa = 2 * sqrt(A) * al;
    if (high)
        return bq_norm(A * ((A + 1) + (A - 1) * cw + sa), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - sa),
                       (A + 1) - (A - 1) * cw + sa, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - sa);
    return bq_norm(A * ((A + 1) - (A - 1) * cw + sa), 2 * A * ((A - 1) - (A + 1) * cw), A * ((A + 1) - (A - 1) * cw - sa),
                   (A + 1) + (A - 1) * cw + sa, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - sa);
}
/// |H(e^jw)| in dB for drawing curves.
static double bq_mag_db(const bq_coef *c, double fs, double hz) {
    double w = 2 * M_PI * hz / fs;
    double cr = cos(w), ci = -sin(w), c2r = cos(2 * w), c2i = -sin(2 * w);
    double nr = c->b0 + c->b1 * cr + c->b2 * c2r, ni = c->b1 * ci + c->b2 * c2i;
    double dr = 1 + c->a1 * cr + c->a2 * c2r, di = c->a1 * ci + c->a2 * c2i;
    double m = sqrt((nr * nr + ni * ni) / (dr * dr + di * di));
    return 20 * log10(m > 1e-12 ? m : 1e-12);
}

// MARK: - Look-ahead peak limiter (1 or 2 channels, linked)

typedef struct {
    int la;                         // look-ahead in frames
    int pos;
    float buf[2][LIM_MAX];          // delayed audio
    float tgt[LIM_MAX];             // per-frame target gain
    float g, ceil, att, rel;
    float minG;                     // lowest gain this block (meter)
} limiter;

static void lim_setup(limiter *l, double fs, float ceilDB) {
    int la = (int)lround(fs * 0.0015);
    if (la < 1) la = 1;
    if (la > LIM_MAX) la = LIM_MAX;
    if (la != l->la) { memset(l->buf, 0, sizeof l->buf); for (int i = 0; i < LIM_MAX; i++) l->tgt[i] = 1; l->pos = 0; l->g = 1; }
    l->la = la;
    l->ceil = db2lin(ceilDB);
    l->att = 1.0f - expf(-5.0f / (float)la);   // ~99 % of the way within the look-ahead
    l->rel = tc(fs, 80);
}
/// Processes one frame. `x` has `ch` samples; output written back into `x`.
static inline void lim_run(limiter *l, float *x, int ch) {
    float pk = fabsf(x[0]);
    if (ch > 1 && fabsf(x[1]) > pk) pk = fabsf(x[1]);
    int p = l->pos;
    l->tgt[p] = pk > l->ceil ? l->ceil / pk : 1.0f;
    float y0 = l->buf[0][p], y1 = l->buf[1][p];
    l->buf[0][p] = x[0];
    if (ch > 1) l->buf[1][p] = x[1];
    float m = 1.0f;
    for (int i = 0; i < l->la; i++) if (l->tgt[i] < m) m = l->tgt[i];
    l->g += (m - l->g) * (m < l->g ? l->att : l->rel);
    if (l->g < l->minG) l->minG = l->g;
    l->pos = (p + 1) % l->la;
    float c = l->ceil;
    x[0] = clampf(y0 * l->g, -c, c);
    if (ch > 1) x[1] = clampf(y1 * l->g, -c, c);
}

// MARK: - Microphone chain

struct es_mic_chain {
    double fs;
    seqlock lock;
    es_mic_params shared, cur, tmp;
    uint32_t curSeq;

    float inGain, outGain;
    bq_coef hpfC[2]; bq_state hpfS[2];

    DenoiseState *rn;
    float nsIn[NS_FRAME], nsOut[NS_FRAME], nsScratch[NS_FRAME];
    float nsDry[NS_LATENCY];            // post-HPF signal delayed by the NS latency, for the wet/dry mix
    int nsPos, nsDryPos;
    float vad;

    float dly[DELAY_MAX]; int dlyPos;    // dry (after input gain) for A/B, delayed by chain latency
    float fade, fadeK;

    float gateEnv, gateGainDB, gateHold; bool gateOpen;
    float gateAttEnv, gateRelEnv, gateOpenK, gateCloseK;

    float agcPow, agcGainDB, agcPowK;
    float stPow, stPowK, speechDB, speechRel;   // short-term level + slow "own voice" level tracker

    float compPow, compGainDB, compPowK, compAtt, compRel, compMakeup;

    bq_coef deC; bq_state deS; float deEnv, deGain, deAtt, deRel, deGainAtt, deGainRel;

    bq_coef eqC[3]; bq_state eqS[3];
    limiter lim;

    _Atomic float mInPeak, mInRms, mOutPeak, mOutRms, mVad, mGate, mAgc, mComp, mDeess, mLim, mVoice;
    _Atomic float pendingVoice;   // NAN = none
    _Atomic uint32_t mBlocks;
    _Atomic double sTot, sVoice, sPause, sPauseIn, sPauseOut, sVoiceOut, sLim;   // written by the audio thread only
};

void es_mic_default_params(es_mic_params *p) {
    *p = (es_mic_params){
        .bypass = 0, .inputGainDB = 0,
        .hpfOn = 1, .hpfHz = 80,
        .nsOn = 1, .nsStrength = 0.85f,
        .gateOn = 1, .gateThresholdDB = -50, .gateRangeDB = 24, .gateUseVAD = 1,
        .agcOn = 1, .agcTargetDB = -20, .agcMaxGainDB = 15,
        .compOn = 1, .compThresholdDB = -24, .compRatio = 3, .compAttackMs = 8, .compReleaseMs = 160, .compMakeupDB = 3,
        .deessOn = 1, .deessFreqHz = 6500, .deessThresholdDB = -30, .deessMaxReductionDB = 8,
        .eqOn = 1, .eqLowHz = 160, .eqLowDB = -1.5f, .eqPresenceHz = 3500, .eqPresenceDB = 2.5f, .eqAirHz = 10000, .eqAirDB = 1.5f,
        .limiterOn = 1, .limiterCeilingDB = -1,
        .outputGainDB = 0,
    };
}

static void mic_apply_params(es_mic_chain *c) {
    const es_mic_params *p = &c->cur;
    double fs = c->fs;
    c->inGain = db2lin(clampf(p->inputGainDB, -24, 40));
    c->outGain = db2lin(clampf(p->outputGainDB, -24, 24));
    c->hpfC[0] = bq_highpass(fs, p->hpfHz, 0.5412);   // 4th-order Butterworth = two biquads
    c->hpfC[1] = bq_highpass(fs, p->hpfHz, 1.3066);
    c->compAtt = tc(fs, clampf(p->compAttackMs, 0.5f, 200));
    c->compRel = tc(fs, clampf(p->compReleaseMs, 10, 2000));
    c->compMakeup = p->compMakeupDB;
    c->deC = bq_bandpass(fs, p->deessFreqHz, 1.4);
    c->eqC[0] = bq_shelf(fs, p->eqLowHz, p->eqLowDB, false);
    c->eqC[1] = bq_peak(fs, p->eqPresenceHz, 0.9, p->eqPresenceDB);
    c->eqC[2] = bq_shelf(fs, p->eqAirHz, p->eqAirDB, true);
    lim_setup(&c->lim, fs, clampf(p->limiterCeilingDB, -12, 0));
}

es_mic_chain *es_mic_create(double fs, const void *model, int modelLength) {
    es_mic_chain *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->fs = fs > 0 ? fs : 48000;
    if (model && modelLength > 0) {
        // RNNModel only references the blob; the caller keeps it alive for the chain's lifetime.
        RNNModel *m = rnnoise_model_from_buffer(model, modelLength);
        c->rn = m ? rnnoise_create(m) : NULL;   // the model struct is tiny; leaked on purpose (shared blob)
    }
    es_mic_default_params(&c->shared);
    c->cur = c->shared;
    c->curSeq = 0;
    c->fadeK = tc(c->fs, 6);
    c->gateOpenK = tc(c->fs, 2); c->gateCloseK = tc(c->fs, 120);
    c->gateAttEnv = tc(c->fs, 1); c->gateRelEnv = tc(c->fs, 80);
    c->agcPowK = tc(c->fs, 400);
    c->stPowK = tc(c->fs, 50);
    atomic_store(&c->pendingVoice, NAN);
    c->speechDB = -28; c->speechRel = (float)(1.0 / c->fs);   // typical close-talk level; decays 1 dB/s
    c->compPowK = tc(c->fs, 5);
    c->deAtt = tc(c->fs, 0.5f); c->deRel = tc(c->fs, 50); c->deGainAtt = tc(c->fs, 1); c->deGainRel = tc(c->fs, 40);
    c->deGain = 1; c->gateGainDB = 0; c->agcGainDB = 0;
    c->lim.la = 0;
    mic_apply_params(c);
    return c;
}

void es_mic_destroy(es_mic_chain *c) {
    if (!c) return;
    if (c->rn) rnnoise_destroy(c->rn);
    free(c);
}

void es_mic_reset(es_mic_chain *c) {
    memset(c->hpfS, 0, sizeof c->hpfS); memset(c->eqS, 0, sizeof c->eqS); memset(&c->deS, 0, sizeof c->deS);
    memset(c->nsIn, 0, sizeof c->nsIn); memset(c->nsOut, 0, sizeof c->nsOut); memset(c->nsDry, 0, sizeof c->nsDry); c->nsDryPos = 0;
    memset(c->dly, 0, sizeof c->dly);
    c->nsPos = 0; c->dlyPos = 0; c->gateEnv = 0; c->gateHold = 0; c->compPow = 0; c->compGainDB = 0;
    c->deEnv = 0; c->deGain = 1; c->agcPow = 0; c->lim.la = 0;
    lim_setup(&c->lim, c->fs, c->cur.limiterCeilingDB);
}

void es_mic_set_params(es_mic_chain *c, const es_mic_params *p) { seq_write(&c->lock, &c->shared, p, sizeof *p); }

uint32_t es_mic_latency(es_mic_chain *c) {
    return (uint32_t)((c->cur.nsOn && c->rn ? NS_LATENCY : 0) + (c->cur.limiterOn ? (c->lim.la > 0 ? c->lim.la : 0) : 0));
}

void es_mic_get_meters(es_mic_chain *c, es_mic_meters *m) {
    m->inPeak = atomic_load(&c->mInPeak); m->inRms = atomic_load(&c->mInRms);
    m->outPeak = atomic_load(&c->mOutPeak); m->outRms = atomic_load(&c->mOutRms);
    m->vad = atomic_load(&c->mVad); m->gateDB = atomic_load(&c->mGate); m->agcDB = atomic_load(&c->mAgc);
    m->compDB = atomic_load(&c->mComp); m->deessDB = atomic_load(&c->mDeess); m->limDB = atomic_load(&c->mLim);
    m->voiceDB = atomic_load(&c->mVoice);
    m->blocks = atomic_load(&c->mBlocks);
    m->totFrames = atomic_load(&c->sTot); m->voiceFrames = atomic_load(&c->sVoice); m->pauseFrames = atomic_load(&c->sPause);
    m->pauseInSq = atomic_load(&c->sPauseIn); m->pauseOutSq = atomic_load(&c->sPauseOut);
    m->voiceOutSq = atomic_load(&c->sVoiceOut); m->limFrames = atomic_load(&c->sLim);
}

void es_mic_set_voice_level(es_mic_chain *c, float db) { atomic_store(&c->pendingVoice, db); }

void es_mic_process(es_mic_chain *c, float *buf, uint32_t frames, float *tap) {
    if (seq_read(&c->lock, &c->curSeq, &c->cur, &c->shared, &c->tmp, sizeof c->cur)) mic_apply_params(c);
    float pv = atomic_load_explicit(&c->pendingVoice, memory_order_relaxed);
    if (!isnan(pv)) { c->speechDB = clampf(pv, -50, 0); atomic_store_explicit(&c->pendingVoice, NAN, memory_order_relaxed); }
    const es_mic_params *p = &c->cur;
    const bool ns = p->nsOn && c->rn;
    const float nsMix = clampf(p->nsStrength, 0, 1);
    const int latency = (ns ? NS_LATENCY : 0) + (p->limiterOn ? c->lim.la : 0);
    const float fadeTarget = p->bypass ? 1.0f : 0.0f;
    const float gateThr = p->gateThresholdDB, gateRange = -fabsf(p->gateRangeDB);
    const float holdFrames = (float)(c->fs * 0.2);
    const float agcUp = (float)(6.0 / c->fs), agcDown = (float)(12.0 / c->fs);   // dB per sample
    const float knee = 6.0f, ratio = p->compRatio < 1 ? 1 : p->compRatio;
    const float deThr = p->deessThresholdDB, deMax = fabsf(p->deessMaxReductionDB);

    float inPk = 0, inSq = 0, outPk = 0, outSq = 0;
    uint32_t voiceN = 0, talkN = 0;
    float gateMin = 0, compMin = 0, deMin = 0;
    c->lim.minG = 1;

    for (uint32_t i = 0; i < frames; i++) {
        float x = buf[i] * c->inGain;
        float ax = fabsf(x); if (ax > inPk) inPk = ax; inSq += x * x;

        // A/B dry path, delayed by the chain latency so switching does not jump in time.
        c->dly[c->dlyPos] = x;
        int rd = c->dlyPos - latency; if (rd < 0) rd += DELAY_MAX;
        float dry = c->dly[rd];
        if (++c->dlyPos == DELAY_MAX) c->dlyPos = 0;

        if (p->hpfOn) { x = bq_run(&c->hpfC[0], &c->hpfS[0], x); x = bq_run(&c->hpfC[1], &c->hpfS[1], x); }
        if (tap) tap[i] = x;

        if (ns) {
            c->nsIn[c->nsPos] = x;
            float d0 = c->nsDry[c->nsDryPos];
            c->nsDry[c->nsDryPos] = x;
            if (++c->nsDryPos == NS_LATENCY) c->nsDryPos = 0;
            float den = c->nsOut[c->nsPos];
            x = den * nsMix + d0 * (1 - nsMix);
            if (++c->nsPos == NS_FRAME) {
                c->nsPos = 0;
                for (int k = 0; k < NS_FRAME; k++) c->nsScratch[k] = c->nsIn[k] * 32768.0f;
                float v = rnnoise_process_frame(c->rn, c->nsOut, c->nsScratch);
                for (int k = 0; k < NS_FRAME; k++) c->nsOut[k] *= (1.0f / 32768.0f);
                c->vad = v;
            }
        }

        // Own-voice tracker: the headset mic sits close to the mouth, so the wearer is the loudest
        // talker. Background voices (which RNNoise keeps, they are speech) stay > 15 dB below.
        c->stPow += (x * x - c->stPow) * c->stPowK;
        float stDB = pow2db(c->stPow);
        bool talking = ns ? c->vad > 0.6f : stDB > gateThr + 6;
        if (talking && stDB > c->speechDB) c->speechDB = stDB;
        else c->speechDB = fmaxf(-50.0f, c->speechDB - c->speechRel);
        bool ownVoice = talking && stDB > c->speechDB - 12;
        voiceN += ownVoice; talkN += talking;

        // Gate / expander (hysteresis 4 dB, 200 ms hold, optional VAD key). The threshold rises
        // with the own-voice level so background talkers do not hold the gate open.
        if (p->gateOn) {
            // Detector: 50 ms RMS (peaks of background chatter would hold a peak detector open).
            float envDB = stDB;
            float thr = fmaxf(gateThr, c->speechDB - 14);
            bool voice = p->gateUseVAD && ownVoice;
            if (envDB > thr || voice) { c->gateOpen = true; c->gateHold = holdFrames; }
            else if (c->gateHold > 0) c->gateHold -= 1;
            else if (envDB < thr - 4) c->gateOpen = false;
            float target = c->gateOpen ? 0.0f : fmaxf(gateRange, (envDB - thr) * 3.0f);
            c->gateGainDB += (target - c->gateGainDB) * (target > c->gateGainDB ? c->gateOpenK : c->gateCloseK);
            x *= db2lin(c->gateGainDB);
            if (c->gateGainDB < gateMin) gateMin = c->gateGainDB;
        }

        // Automatic level: learns speech loudness only while someone is talking.
        if (p->agcOn) {
            if (ownVoice) {
                c->agcPow += (x * x - c->agcPow) * c->agcPowK;
                // agcPow is measured before the AGC gain, so "want" is the absolute gain to reach the target.
                float want = clampf(p->agcTargetDB - pow2db(c->agcPow), -12, fmaxf(0, p->agcMaxGainDB));
                if (want > c->agcGainDB) c->agcGainDB = fminf(want, c->agcGainDB + agcUp);
                else c->agcGainDB = fmaxf(want, c->agcGainDB - agcDown);
            }
            x *= db2lin(c->agcGainDB);
        }

        // Compressor: RMS detector, soft knee.
        if (p->compOn) {
            c->compPow += (x * x - c->compPow) * c->compPowK;
            float lv = pow2db(c->compPow) + 3.01f;   // RMS -> sine-peak-ish reference
            float over = lv - p->compThresholdDB, gr;
            if (over <= -knee / 2) gr = 0;
            else if (over >= knee / 2) gr = over * (1 / ratio - 1);
            else { float t = over + knee / 2; gr = (1 / ratio - 1) * t * t / (2 * knee); }
            c->compGainDB += (gr - c->compGainDB) * (gr < c->compGainDB ? c->compAtt : c->compRel);
            x *= db2lin(c->compGainDB + c->compMakeup);
            if (c->compGainDB < compMin) compMin = c->compGainDB;
        }

        // De-esser: dynamic cut of the sibilance band only.
        if (p->deessOn) {
            float band = bq_run(&c->deC, &c->deS, x);
            float ab = fabsf(band);
            c->deEnv += (ab - c->deEnv) * (ab > c->deEnv ? c->deAtt : c->deRel);
            float red = clampf((lin2db(c->deEnv) - deThr) * 0.75f, 0, deMax);
            float g = db2lin(-red);
            c->deGain += (g - c->deGain) * (g < c->deGain ? c->deGainAtt : c->deGainRel);
            x += (c->deGain - 1) * band;
            float gdb = lin2db(c->deGain); if (gdb < deMin) deMin = gdb;
        }

        if (p->eqOn) for (int k = 0; k < 3; k++) x = bq_run(&c->eqC[k], &c->eqS[k], x);
        x *= c->outGain;
        if (p->limiterOn) lim_run(&c->lim, &x, 1);
        else x = clampf(x, -1, 1);

        // A/B crossfade.
        c->fade += (fadeTarget - c->fade) * c->fadeK;
        float y = x + (clampf(dry, -1, 1) - x) * c->fade;
        buf[i] = y;
        float ay = fabsf(y); if (ay > outPk) outPk = ay; outSq += y * y;
    }

    for (int k = 0; k < 2; k++) bq_flush(&c->hpfS[k]);
    for (int k = 0; k < 3; k++) bq_flush(&c->eqS[k]);
    bq_flush(&c->deS);
    if (c->stPow < 1e-20f) c->stPow = 0;
    if (c->compPow < 1e-20f) c->compPow = 0;

    float n = frames ? (float)frames : 1;
    atomic_store_explicit(&c->mInPeak, inPk, memory_order_relaxed);
    atomic_store_explicit(&c->mInRms, sqrtf(inSq / n), memory_order_relaxed);
    atomic_store_explicit(&c->mOutPeak, outPk, memory_order_relaxed);
    atomic_store_explicit(&c->mOutRms, sqrtf(outSq / n), memory_order_relaxed);
    atomic_store_explicit(&c->mVad, ns ? c->vad : 0, memory_order_relaxed);
    atomic_store_explicit(&c->mGate, gateMin, memory_order_relaxed);
    atomic_store_explicit(&c->mAgc, p->agcOn ? c->agcGainDB : 0, memory_order_relaxed);
    atomic_store_explicit(&c->mComp, compMin, memory_order_relaxed);
    atomic_store_explicit(&c->mDeess, deMin, memory_order_relaxed);
    atomic_store_explicit(&c->mLim, p->limiterOn ? lin2db(c->lim.minG) : 0, memory_order_relaxed);
    atomic_store_explicit(&c->mVoice, c->speechDB, memory_order_relaxed);
    atomic_fetch_add_explicit(&c->mBlocks, 1, memory_order_relaxed);
    // Cumulative statistics (single writer, so load + store is enough).
    #define ACC(field, v) atomic_store_explicit(&c->field, atomic_load_explicit(&c->field, memory_order_relaxed) + (v), memory_order_relaxed)
    ACC(sTot, frames);
    if (voiceN * 2 > frames) { ACC(sVoice, frames); ACC(sVoiceOut, outSq); }
    else if (talkN == 0) { ACC(sPause, frames); ACC(sPauseIn, inSq); ACC(sPauseOut, outSq); }
    if (p->limiterOn && c->lim.minG < 0.944f) ACC(sLim, frames);
}

void es_mic_process_offline(const es_mic_params *p, double rate, const void *model, int modelLength,
                            const float *in, float *out, uint32_t frames, uint32_t block) {
    es_mic_chain *c = es_mic_create(rate, model, modelLength);
    if (!c) return;
    es_mic_set_params(c, p);
    if (block == 0 || block > SCRATCH) block = 512;
    // Run once on silence so the new parameters are applied before measuring the latency.
    float z[1] = { 0 };
    es_mic_process(c, z, 0, NULL);
    es_mic_reset(c);
    uint32_t lat = es_mic_latency(c);
    uint32_t total = frames + lat;
    float *tmp = calloc(total, sizeof(float));
    memcpy(tmp, in, frames * sizeof(float));
    for (uint32_t i = 0; i < total; i += block) {
        uint32_t n = total - i < block ? total - i : block;
        es_mic_process(c, tmp + i, n, NULL);
    }
    memcpy(out, tmp + lat, frames * sizeof(float));
    free(tmp);
    es_mic_destroy(c);
}

// MARK: - Headphone chain

const float es_eq_frequencies[ES_EQ_BANDS] = { 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 };
#define EQ_Q 1.41

struct es_out_chain {
    double fs;
    seqlock lock;
    es_out_params shared, cur, tmp;
    uint32_t curSeq;
    float preamp, gl, gr, stGain;
    bq_coef eqC[ES_EQ_BANDS]; bq_state eqS[2][ES_EQ_BANDS]; bool eqActive[ES_EQ_BANDS];
    float xfK, xfA, xfC, xfL, xfR;   // crossfeed: one-pole LP coefficient, direct LF gain, cross gain, LP states
    limiter lim;
    _Atomic float mPkL, mPkR, mLim, mSt;
    _Atomic uint32_t mBlocks, mUnderruns;
    _Atomic double sTot, sSq, sAudible, sLoud, sLim;   // written by the audio thread only
};

void es_out_default_params(es_out_params *p) {
    memset(p, 0, sizeof *p);
    p->eqOn = 1; p->crossfeedOn = 0; p->crossfeedFeedDB = 6; p->crossfeedCutHz = 700;
    p->limiterOn = 1; p->limiterCeilingDB = -0.3f;
    p->sidetoneOn = 0; p->sidetoneGainDB = -12;
}

static void out_apply_params(es_out_chain *c) {
    const es_out_params *p = &c->cur;
    c->preamp = db2lin(clampf(p->preampDB, -30, 12));
    for (int b = 0; b < ES_EQ_BANDS; b++) {
        c->eqC[b] = bq_peak(c->fs, es_eq_frequencies[b], EQ_Q, clampf(p->eqGainsDB[b], -15, 15));
        c->eqActive[b] = fabsf(p->eqGainsDB[b]) >= 0.01f;
    }
    float bal = clampf(p->balance, -1, 1);
    c->gl = bal > 0 ? 1 - bal : 1;
    c->gr = bal < 0 ? 1 + bal : 1;
    float cut = clampf(p->crossfeedCutHz, 300, 2000);
    c->xfK = 1.0f - expf(-2.0f * (float)M_PI * cut / (float)c->fs);
    float cross = db2lin(-clampf(p->crossfeedFeedDB, 1, 15));
    c->xfA = 1.0f / (1.0f + cross);   // low frequencies: direct a, cross a*c, sum 1
    c->xfC = c->xfA * cross;
    c->stGain = db2lin(clampf(p->sidetoneGainDB, -60, 12));
    lim_setup(&c->lim, c->fs, clampf(p->limiterCeilingDB, -12, 0));
}

es_out_chain *es_out_create(double fs) {
    es_out_chain *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->fs = fs > 0 ? fs : 48000;
    es_out_default_params(&c->shared);
    c->cur = c->shared;
    out_apply_params(c);
    return c;
}
void es_out_destroy(es_out_chain *c) { free(c); }
void es_out_set_params(es_out_chain *c, const es_out_params *p) { seq_write(&c->lock, &c->shared, p, sizeof *p); }

void es_out_get_meters(es_out_chain *c, es_out_meters *m) {
    m->outPeakL = atomic_load(&c->mPkL); m->outPeakR = atomic_load(&c->mPkR);
    m->limDB = atomic_load(&c->mLim); m->sidetonePeak = atomic_load(&c->mSt);
    m->blocks = atomic_load(&c->mBlocks); m->sidetoneUnderruns = atomic_load(&c->mUnderruns);
    m->totFrames = atomic_load(&c->sTot); m->sumSq = atomic_load(&c->sSq); m->audibleFrames = atomic_load(&c->sAudible);
    m->loudFrames = atomic_load(&c->sLoud); m->limFrames = atomic_load(&c->sLim);
}

void es_out_process(es_out_chain *c, float *buf, uint32_t frames, const float *st) {
    if (seq_read(&c->lock, &c->curSeq, &c->cur, &c->shared, &c->tmp, sizeof c->cur)) out_apply_params(c);
    const es_out_params *p = &c->cur;
    float pkL = 0, pkR = 0, pkS = 0, sq = 0;
    c->lim.minG = 1;
    for (uint32_t i = 0; i < frames; i++) {
        float l = buf[2 * i] * c->preamp, r = buf[2 * i + 1] * c->preamp;
        if (p->eqOn) for (int b = 0; b < ES_EQ_BANDS; b++) {
            if (!c->eqActive[b]) continue;
            l = bq_run(&c->eqC[b], &c->eqS[0][b], l);
            r = bq_run(&c->eqC[b], &c->eqS[1][b], r);
        }
        if (p->crossfeedOn) {
            c->xfL += (l - c->xfL) * c->xfK;
            c->xfR += (r - c->xfR) * c->xfK;
            float nl = l - (1 - c->xfA) * c->xfL + c->xfC * c->xfR;
            float nr = r - (1 - c->xfA) * c->xfR + c->xfC * c->xfL;
            l = nl; r = nr;
        }
        if (p->mono) { float m = 0.5f * (l + r); l = m; r = m; }
        l *= c->gl; r *= c->gr;
        if (st) {
            float s = st[i] * c->stGain;
            if (fabsf(s) > pkS) pkS = fabsf(s);
            l += s; r += s;
        }
        float fr[2] = { l, r };
        if (p->limiterOn) lim_run(&c->lim, fr, 2);
        else { fr[0] = clampf(fr[0], -1, 1); fr[1] = clampf(fr[1], -1, 1); }
        buf[2 * i] = fr[0]; buf[2 * i + 1] = fr[1];
        if (fabsf(fr[0]) > pkL) pkL = fabsf(fr[0]);
        if (fabsf(fr[1]) > pkR) pkR = fabsf(fr[1]);
        sq += 0.5f * (fr[0] * fr[0] + fr[1] * fr[1]);
    }
    for (int b = 0; b < ES_EQ_BANDS; b++) { bq_flush(&c->eqS[0][b]); bq_flush(&c->eqS[1][b]); }
    if (fabsf(c->xfL) < 1e-20f) c->xfL = 0;
    if (fabsf(c->xfR) < 1e-20f) c->xfR = 0;
    atomic_store_explicit(&c->mPkL, pkL, memory_order_relaxed);
    atomic_store_explicit(&c->mPkR, pkR, memory_order_relaxed);
    atomic_store_explicit(&c->mSt, pkS, memory_order_relaxed);
    atomic_store_explicit(&c->mLim, p->limiterOn ? lin2db(c->lim.minG) : 0, memory_order_relaxed);
    atomic_fetch_add_explicit(&c->mBlocks, 1, memory_order_relaxed);
    if (frames) {
        float ms = sq / (float)frames;
        ACC(sTot, frames); ACC(sSq, sq);
        if (ms > 1e-6f) ACC(sAudible, frames);          // -60 dBFS
        if (ms > 0.0631f) ACC(sLoud, frames);           // -12 dBFS
        if (p->limiterOn && c->lim.minG < 0.944f) ACC(sLim, frames);
    }
}

float es_out_eq_response_db(const es_out_params *p, double fs, double hz) {
    double db = p->preampDB;
    if (p->eqOn) for (int b = 0; b < ES_EQ_BANDS; b++) {
        bq_coef k = bq_peak(fs, es_eq_frequencies[b], EQ_Q, clampf(p->eqGainsDB[b], -15, 15));
        db += bq_mag_db(&k, fs, hz);
    }
    return (float)db;
}

// MARK: - Engine

struct es_engine {
    es_mic_chain *mic;
    es_out_chain *out;
    const void *model; int modelLen;
    double outRate, micRate;

    // Sidetone: single producer (mic IO thread), single consumer (headphone IO thread).
    float ring[RING];
    _Atomic uint64_t wpos;            // frames written (mic thread)
    _Atomic uint64_t rposPub;         // floor of the read position (headphone thread)
    double rpos;                      // headphone thread only
    bool rposValid;
    _Atomic int source;
    _Atomic int sidetoneOn;

    float micBuf[SCRATCH], tap[SCRATCH];          // mic thread scratch
    float outBuf[SCRATCH * 2], stBuf[SCRATCH];    // headphone thread scratch

    _Atomic(float *) recRaw;
    _Atomic(float *) recProc;
    _Atomic uint32_t recCap, recPos;
    _Atomic int recOn;
};

es_engine *es_engine_create(const void *model, int modelLength) {
    es_engine *e = calloc(1, sizeof *e);
    if (!e) return NULL;
    e->model = model; e->modelLen = modelLength;
    e->outRate = 48000; e->micRate = 48000;
    e->mic = es_mic_create(48000, model, modelLength);
    e->out = es_out_create(48000);
    return e;
}
void es_engine_destroy(es_engine *e) {
    if (!e) return;
    es_mic_destroy(e->mic); es_out_destroy(e->out); free(e);
}
es_mic_chain *es_engine_mic(es_engine *e) { return e->mic; }
es_out_chain *es_engine_out(es_engine *e) { return e->out; }
void es_engine_set_sidetone_source(es_engine *e, es_sidetone_source s) { atomic_store(&e->source, (int)s); }
void es_engine_set_sidetone_enabled(es_engine *e, int on) { atomic_store(&e->sidetoneOn, on); }

void es_engine_configure(es_engine *e, double outRate, double micRate) {
    if (outRate > 0 && outRate != e->outRate) {
        es_out_params p = e->out->shared;
        es_out_destroy(e->out); e->out = es_out_create(outRate); es_out_set_params(e->out, &p);
        e->outRate = outRate;
    }
    if (micRate > 0 && micRate != e->micRate) {
        es_mic_params p = e->mic->shared;
        es_mic_destroy(e->mic); e->mic = es_mic_create(micRate, e->model, e->modelLen); es_mic_set_params(e->mic, &p);
        e->micRate = micRate;
    }
    atomic_store(&e->wpos, 0); atomic_store(&e->rposPub, 0); e->rposValid = false;
}

static const AudioBuffer *firstBuffer(const AudioBufferList *l) {
    if (!l) return NULL;
    for (UInt32 i = 0; i < l->mNumberBuffers; i++)
        if (l->mBuffers[i].mData && l->mBuffers[i].mNumberChannels > 0 && l->mBuffers[i].mDataByteSize > 0) return &l->mBuffers[i];
    return NULL;
}

/// Reads `frames` sidetone samples at the headphone rate. Keeps latency low: if the producer is far
/// ahead it skips forward; if it is behind it plays silence for the missing part.
static void sidetone_read(es_engine *e, float *dst, uint32_t frames) {
    uint64_t w = atomic_load_explicit(&e->wpos, memory_order_acquire);
    double step = e->micRate / e->outRate;
    double need = frames * step + 2;
    double target = need + 64 * step;                 // ~1.3 ms cushion
    if (!e->rposValid || (double)w - e->rpos > need + 1536 || e->rpos > (double)w) {
        e->rpos = (double)w - target; if (e->rpos < 0) e->rpos = 0; e->rposValid = true;
    }
    for (uint32_t i = 0; i < frames; i++) {
        uint64_t i0 = (uint64_t)e->rpos;
        if (i0 + 1 >= w) {               // underrun
            for (; i < frames; i++) dst[i] = 0;
            atomic_fetch_add_explicit(&e->out->mUnderruns, 1, memory_order_relaxed);
            e->rposValid = false;
            break;
        }
        double f = e->rpos - (double)i0;
        float a = e->ring[i0 & (RING - 1)], b = e->ring[(i0 + 1) & (RING - 1)];
        dst[i] = a + (b - a) * (float)f;
        e->rpos += step;
    }
    atomic_store_explicit(&e->rposPub, (uint64_t)e->rpos, memory_order_release);
}

OSStatus es_out_ioproc(AudioObjectID dev, const AudioTimeStamp *_Nonnull now, const AudioBufferList *_Nonnull in,
                       const AudioTimeStamp *_Nonnull inTime, AudioBufferList *_Nonnull out, const AudioTimeStamp *_Nonnull outTime, void *_Nullable ctx) {
    (void)dev; (void)now; (void)inTime; (void)outTime;
    es_engine *e = ctx;
    for (UInt32 i = 0; out && i < out->mNumberBuffers; i++)
        if (out->mBuffers[i].mData) memset(out->mBuffers[i].mData, 0, out->mBuffers[i].mDataByteSize);
    const AudioBuffer *src = firstBuffer(in);
    AudioBuffer *dst = (AudioBuffer *)firstBuffer(out);
    if (!dst) return noErr;
    UInt32 dCh = dst->mNumberChannels;
    UInt32 total = dst->mDataByteSize / (4 * dCh);
    UInt32 sCh = src ? src->mNumberChannels : 0;
    if (src) { UInt32 sf = src->mDataByteSize / (4 * sCh); if (sf < total) total = sf; }
    const float *sp = src ? (const float *)src->mData : NULL;
    float *dp = (float *)dst->mData;
    bool wantSidetone = atomic_load_explicit(&e->sidetoneOn, memory_order_relaxed) != 0;
    for (UInt32 off = 0; off < total; off += SCRATCH) {
        UInt32 n = total - off < SCRATCH ? total - off : SCRATCH;
        for (UInt32 f = 0; f < n; f++) {
            float l = sp ? sp[(off + f) * sCh] : 0;
            float r = sp ? sp[(off + f) * sCh + (sCh > 1 ? 1 : 0)] : 0;
            e->outBuf[2 * f] = l; e->outBuf[2 * f + 1] = r;
        }
        if (wantSidetone) sidetone_read(e, e->stBuf, n);
        es_out_process(e->out, e->outBuf, n, wantSidetone ? e->stBuf : NULL);
        for (UInt32 f = 0; f < n; f++)
            for (UInt32 ch = 0; ch < dCh; ch++) dp[(off + f) * dCh + ch] = e->outBuf[2 * f + (ch & 1)];
    }
    return noErr;
}

OSStatus es_mic_ioproc(AudioObjectID dev, const AudioTimeStamp *_Nonnull now, const AudioBufferList *_Nonnull in,
                       const AudioTimeStamp *_Nonnull inTime, AudioBufferList *_Nonnull out, const AudioTimeStamp *_Nonnull outTime, void *_Nullable ctx) {
    (void)dev; (void)now; (void)inTime; (void)outTime;
    es_engine *e = ctx;
    for (UInt32 i = 0; out && i < out->mNumberBuffers; i++)
        if (out->mBuffers[i].mData) memset(out->mBuffers[i].mData, 0, out->mBuffers[i].mDataByteSize);
    const AudioBuffer *src = firstBuffer(in);
    if (!src) return noErr;
    AudioBuffer *dst = (AudioBuffer *)firstBuffer(out);
    UInt32 sCh = src->mNumberChannels;
    UInt32 total = src->mDataByteSize / (4 * sCh);
    UInt32 dCh = dst ? dst->mNumberChannels : 0;
    if (dst) { UInt32 df = dst->mDataByteSize / (4 * dCh); if (df < total) total = df; }
    const float *sp = (const float *)src->mData;
    float *dp = dst ? (float *)dst->mData : NULL;
    int source = atomic_load_explicit(&e->source, memory_order_relaxed);
    int rec = atomic_load_explicit(&e->recOn, memory_order_acquire);
    for (UInt32 off = 0; off < total; off += SCRATCH) {
        UInt32 n = total - off < SCRATCH ? total - off : SCRATCH;
        for (UInt32 f = 0; f < n; f++) e->micBuf[f] = sp[(off + f) * sCh];
        if (rec) {
            float *raw = atomic_load_explicit(&e->recRaw, memory_order_relaxed);
            uint32_t pos = atomic_load_explicit(&e->recPos, memory_order_relaxed), cap = atomic_load_explicit(&e->recCap, memory_order_relaxed);
            for (UInt32 f = 0; f < n && pos + f < cap; f++) raw[pos + f] = e->micBuf[f];
        }
        es_mic_process(e->mic, e->micBuf, n, e->tap);
        if (rec) {
            float *proc = atomic_load_explicit(&e->recProc, memory_order_relaxed);
            uint32_t pos = atomic_load_explicit(&e->recPos, memory_order_relaxed), cap = atomic_load_explicit(&e->recCap, memory_order_relaxed);
            UInt32 k = 0;
            for (; k < n && pos + k < cap; k++) proc[pos + k] = e->micBuf[k];
            atomic_store_explicit(&e->recPos, pos + k, memory_order_release);
        }
        if (dp) for (UInt32 f = 0; f < n; f++) for (UInt32 ch = 0; ch < dCh; ch++) dp[(off + f) * dCh + ch] = e->micBuf[f];
        // Sidetone ring.
        const float *st = source == ES_SIDETONE_PROCESSED ? e->micBuf : e->tap;
        uint64_t w = atomic_load_explicit(&e->wpos, memory_order_relaxed);
        for (UInt32 f = 0; f < n; f++) e->ring[(w + f) & (RING - 1)] = st[f];
        atomic_store_explicit(&e->wpos, w + n, memory_order_release);
    }
    return noErr;
}

void es_engine_record_start(es_engine *e, float *raw, float *processed, uint32_t capacity) {
    atomic_store(&e->recOn, 0);
    atomic_store(&e->recRaw, raw); atomic_store(&e->recProc, processed);
    atomic_store(&e->recCap, capacity); atomic_store(&e->recPos, 0);
    atomic_store_explicit(&e->recOn, 1, memory_order_release);
}
uint32_t es_engine_record_frames(es_engine *e) { return atomic_load_explicit(&e->recPos, memory_order_acquire); }
void es_engine_record_stop(es_engine *e) { atomic_store(&e->recOn, 0); }
