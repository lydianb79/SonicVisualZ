// Shared by every preset. A preset is a single function:
//
//     float3 render(Ctx c)
//
// returning linear HDR colour (values above 1 glow through the bloom pass).
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 res;    // width, height, time, dt
    float4 bands;  // bass, mid, treble, level
    float4 beat;   // beat pulse, beat count, transition, history phase
    float4 times;  // bassTime, midTime, trebleTime, flowTime
    float4 extra;  // beat phase, kick, snap, bpm
    float4 variation; // section index, blend into it (0..1), -, -
};

struct Ctx {
    float2 uv;          // 0..1, origin top-left (matches texture coordinates)
    float2 p;           // centred, y up, y in -1..1, x in -aspect..aspect
    float2 res;         // pixel size of the scene buffer
    float aspect;
    float time;         // seconds
    float dt;
    float bass;         // smoothed band energies, 0..1
    float mid;
    float treble;
    float level;
    float beat;         // 1 on a beat, decays to 0
    float beatCount;    // increments on every beat
    float beatPhase;    // 0 on a beat, rising to 1 just before the next
    float kick;         // low hits (kick drum, bass notes), decaying 1 -> 0
    float snap;         // high hits (snare, hats, claps), decaying 1 -> 0
    float bpm;          // detected tempo, 0 if unknown
    float section;      // counts up every 16 beats or so: time for a change of scenery
    float sectionBlend; // 0 -> 1 over the first seconds of a section
    float bassTime;     // clocks that run faster when their band is loud
    float midTime;
    float trebleTime;
    float flowTime;
    float histPhase;
    texture2d<float> spectrumTex;
    texture2d<float> waveTex;
    texture2d<float> histTex;
    texture2d<float> prevTex;
    sampler samp;
};

struct VSOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VSOut fullscreen_vs(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VSOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// ---- Audio access ---------------------------------------------------------

// Spectrum, x: 0 (bass) .. 1 (treble), returns 0..1
static float spectrum(Ctx c, float x) {
    return c.spectrumTex.sample(c.samp, float2(x, 0.5)).r;
}

// Oscilloscope waveform, x: 0..1, returns -1..1
static float waveform(Ctx c, float x) {
    return c.waveTex.sample(c.samp, float2(x, 0.5)).r * 2.0 - 1.0;
}

// Spectrum history, age: 0 (now) .. 1 (about two seconds ago)
static float history(Ctx c, float x, float age) {
    float v = (saturate(age) * 125.0 + 1.5 - c.histPhase) / 128.0;
    return c.histTex.sample(c.samp, float2(x, v)).r;
}

// Previous frame of this preset (for trails and feedback)
static float3 feedback(Ctx c, float2 uv) {
    return c.prevTex.sample(c.samp, uv).rgb;
}

// Convert a point in `p` space back to texture coordinates
static float2 p2uv(Ctx c, float2 p) {
    return float2(p.x / c.aspect * 0.5 + 0.5, 0.5 - p.y * 0.5);
}

// ---- Maths ----------------------------------------------------------------

static float gmod(float x, float y) { return x - y * floor(x / y); }

static float2x2 rot(float a) {
    float s = sin(a), co = cos(a);
    return float2x2(co, s, -s, co);
}

static float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

static float hash21(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static float2 hash22(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

static float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
               mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
}

static float fbm(float2 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 5; i++) {
        s += a * vnoise(p);
        p = rot(0.5) * p * 2.02 + float2(17.1, 9.2);
        a *= 0.5;
    }
    return s;
}

// Cosine palette: a + b * cos(2pi * (c * t + d))
static float3 palette(float t, float3 a, float3 b, float3 c, float3 d) {
    return a + b * cos(6.28318 * (c * t + d));
}

// Full rainbow
static float3 spectral(float t) {
    return palette(t, float3(0.5), float3(0.5), float3(1.0), float3(0.0, 0.33, 0.67));
}

// Neon: magenta / violet / cyan / warm
static float3 neon(float t) {
    return palette(t, float3(0.5, 0.4, 0.6), float3(0.5, 0.4, 0.4), float3(1.0, 1.0, 0.8), float3(0.85, 0.2, 0.45));
}

// ---- Variation ------------------------------------------------------------
// A new "section" starts every 16 beats or so. Use these to give each section its own
// camera, shape or palette so a preset keeps evolving.

// A random 0..1 value per section that glides from the previous section's value.
static float vary(Ctx c, float seed) {
    float a = hash11(abs((c.section - 1.0) * 1.37 + seed * 17.3));
    float b = hash11(abs(c.section * 1.37 + seed * 17.3));
    return mix(a, b, smoothstep(0.0, 1.0, c.sectionBlend));
}

// A random 0..1 value per section that changes instantly (for cuts on the beat).
static float pick(Ctx c, float seed) {
    return hash11(abs(c.section * 1.37 + seed * 17.3) + 5.0);
}

// Rotate the hue of a colour by an angle in radians.
static float3 hueShift(float3 col, float angle) {
    float3 k = float3(0.57735);
    float ca = cos(angle), sa = sin(angle);
    return max(col * ca + cross(k, col) * sa + k * dot(k, col) * (1.0 - ca), 0.0);
}

// ---- Flying through repeating worlds --------------------------------------
// A flight made of straight legs joined by rounded 90-degree turns. Each leg runs along a
// different axis than the one before (any of x/y/z, or only x/z when `planar` is 1). If `leg`
// is a multiple of the world's repeat distance, every leg starts from an equivalent spot.

static float3 flightAxis(float k, float planar) {
    float sgn = hash11(k * 7.31 + 1.7) > 0.5 ? 1.0 : -1.0;
    if (planar > 0.5) return gmod(k, 2.0) < 0.5 ? float3(sgn, 0, 0) : float3(0, 0, sgn);
    float a = gmod(k, 3.0);
    return a < 0.5 ? float3(sgn, 0, 0) : (a < 1.5 ? float3(0, sgn, 0) : float3(0, 0, sgn));
}

// Position after travelling `dist`, in the coordinates of leg `kRef` (use floor(dist / leg)).
static float3 flightPos(float dist, float kRef, float leg, float turn, float planar) {
    float k = floor(dist / leg);
    float s = dist - k * leg;
    float sp = max(s - (leg - turn), 0.0);
    float along = turn * 0.5 + min(s, leg - turn) + sp - sp * sp / (2.0 * turn);
    float next = sp * sp / (2.0 * turn);
    float3 p = flightAxis(k, planar) * along + flightAxis(k + 1.0, planar) * next;
    if (k > kRef) p += flightAxis(kRef, planar) * leg;
    return p;
}
