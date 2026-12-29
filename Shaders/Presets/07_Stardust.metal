// name: Stardust
// Flying through a nebula: clouds coloured by bass and mids, stars that flare with the highs.

static float3 starLayer(Ctx c, float2 p, float depth, float seed) {
    float scale = mix(16.0, 0.7, depth);
    float2 g = p * scale + seed * float2(37.2, 91.7);
    float2 id = floor(g);
    float2 f = fract(g) - 0.5;
    float rnd = hash21(id + seed * 13.0);
    if (rnd < 0.72) return float3(0.0);
    float2 offset = (hash22(id + seed) - 0.5) * 0.6;
    float d = length(f - offset);
    float size = (0.015 + 0.035 * hash11(rnd * 91.0)) * (1.0 + 1.0 * c.treble + 1.6 * c.snap * step(0.8, rnd));
    float glow = size * size / (d * d + size * size * 0.08) * smoothstep(0.5, 0.1, d);
    // Diffraction spikes on the biggest stars
    float2 q = abs(f - offset);
    glow += step(0.93, rnd) * size * 0.012 / (q.x * q.y * 60.0 + 0.004) * smoothstep(0.4, 0.0, d);
    float3 tint = mix(float3(0.55, 0.72, 1.0), float3(1.0, 0.72, 0.5), hash11(rnd * 17.0));
    return tint * glow * 0.3;
}

float3 render(Ctx c) {
    float2 p = rot(c.time * 0.02 + vary(c, 1.0) * 3.0) * c.p;
    float r = length(c.p);

    // Nebula
    float2 q = p * mix(0.8, 1.7, vary(c, 2.0));
    float ft = c.flowTime * 0.045;
    float2 w = float2(fbm(q + ft), fbm(q + 7.3 - ft * 0.8));
    float n1 = fbm(q * 1.4 + w * 2.2);
    float n2 = fbm(q * 2.3 - w * 1.6 + 3.1);
    float c1 = smoothstep(0.38, 0.85, n1);
    float c2 = smoothstep(0.38, 0.85, n2);
    float3 col = float3(0.95, 0.1, 0.4) * c1 * c1 * (0.25 + 1.1 * c.bass);
    col += float3(0.05, 0.4, 0.95) * c2 * c2 * (0.25 + 1.1 * c.mid);
    col += float3(0.5, 0.25, 1.0) * c1 * c2 * 0.6;
    col *= 0.6;

    // Stars streaming toward the camera
    for (int i = 0; i < 8; i++) {
        float fi = float(i);
        float depth = fract(fi / 8.0 + c.flowTime * 0.05);
        float fade = smoothstep(0.0, 0.2, depth) * smoothstep(1.0, 0.85, depth);
        float2 lp = rot(fi * 0.8 + depth * 0.6) * c.p;
        col += starLayer(c, lp, depth, fi + 1.0) * fade * (0.4 + depth);
    }

    // Warp flash on the beat
    col += float3(0.6, 0.75, 1.0) * 0.003 / (r * r + 0.02) * (0.3 + 2.0 * c.kick + c.bass);
    col *= 1.0 + 0.3 * c.kick;
    return hueShift(col, (vary(c, 3.0) - 0.5) * 3.2);
}
