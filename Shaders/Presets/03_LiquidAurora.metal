// name: Liquid Aurora
// Light poured into a slow fluid: a waveform ring and three orbiting emitters (bass, mids,
// highs) leave silky trails that swirl and drift outward.

float3 render(Ctx c) {
    float2 p = c.p;
    float r = length(p);
    float k = c.dt * 60.0;

    // Divergence-free flow (the curl of a noise field), so the trails swirl instead of bunching.
    float t = c.time * 0.1;
    float2 q = p * 1.25 + float2(t, -t * 0.6);
    float e = 0.03;
    float n0 = fbm(q);
    float nx = fbm(q + float2(e, 0.0));
    float ny = fbm(q + float2(0.0, e));
    float2 curl = float2(ny - n0, -(nx - n0)) / e;
    float2 flow = curl * (0.0035 + 0.007 * c.level + 0.008 * c.kick);

    // Sample the previous frame slightly closer to the centre -> everything drifts outward.
    // Usually the trails drift outward; in some sections they are drawn into the centre.
    float drift = mix(1.0, -0.7, smoothstep(0.7, 0.9, vary(c, 2.0)));
    float2 src = p * (1.0 - (0.004 + 0.011 * c.bass) * k * drift);
    src = rot((0.003 * sin(c.time * 0.17) + 0.008 * (vary(c, 3.0) - 0.5)) * k) * src;
    float3 old = feedback(c, p2uv(c, src - flow * k));

    // Slowly rotate the hue of the trails and let them fade.
    float3 shifted = float3(dot(old, float3(0.985, 0.015, 0.0)),
                            dot(old, float3(0.0, 0.985, 0.015)),
                            dot(old, float3(0.015, 0.0, 0.985)));
    float3 col = max(shifted * pow(0.966, k) - 0.0015, 0.0);

    // Waveform ring
    float a = atan2(p.y, p.x) / 6.28318 + 0.5;
    float wx = abs(fract(a + c.time * 0.02) * 2.0 - 1.0);
    float w = waveform(c, 0.1 + wx * 0.3);
    float ringR = 0.27 + 0.06 * c.bass + 0.05 * c.kick + w * (0.06 + 0.1 * c.level);
    // The ring unrolls into a horizontal wave in some sections.
    float lineMode = smoothstep(0.6, 0.85, vary(c, 1.0));
    float w2 = waveform(c, 0.1 + c.uv.x * 0.8);
    float d = mix(abs(r - ringR), abs(p.y - w2 * (0.12 + 0.25 * c.level)), lineMode);
    float3 ink = spectral(mix(a * 0.5, c.uv.x * 0.6, lineMode) + c.time * 0.04 + c.beatCount * 0.09 + vary(c, 4.0));
    ink *= ink;
    float line = 0.0035 / (d + 0.0035);
    col += ink * line * line * (0.15 + 0.8 * c.level + 0.5 * c.kick);

    // Three emitters orbiting the ring, one per band
    float3 bands = float3(c.bass, c.mid, c.treble);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float ang = c.flowTime * (0.45 + 0.12 * fi) + fi * 2.0944;
        float orbit = 0.62 + 0.16 * sin(c.time * 0.31 + fi * 2.1);
        float2 pos = orbit * float2(cos(ang), sin(ang) * 0.8);
        float dd = length(p - pos);
        float3 tint = spectral(0.58 + fi * 0.31 + c.time * 0.03);
        col += tint * tint * 0.00035 / (dd * dd + 0.0003) * (0.08 + 1.3 * bands[i]);
    }

    // Sparks on snares and hats
    float2 sg = p * 12.0;
    float sr = hash21(floor(sg) + floor(c.time * 12.0));
    float spark = step(0.992, sr) * smoothstep(0.1, 0.0, length(fract(sg) - 0.5));
    col += spectral(sr * 9.0) * spark * c.snap * 2.5;

    col *= smoothstep(2.6, 1.2, r);
    return col;
}
