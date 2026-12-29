// name: Fractal Bloom
// A folding kaleidoscope: each fold level glows with its own slice of the spectrum.

float3 render(Ctx c) {
    float2 p = c.p * (1.15 - 0.16 * c.bass - 0.09 * c.kick);
    p = rot(c.time * 0.04 + c.bassTime * 0.06) * p;
    float r0 = length(p);

    // Mirror into six petals
    float seg = 6.28318 / (4.0 + floor(pick(c, 1.0) * 4.99));   // 4 to 8 petals, cut on the section
    float a = atan2(p.y, p.x);
    a = abs(gmod(a, seg) - seg * 0.5);
    p = r0 * float2(cos(a), sin(a));

    float3 col = float3(0.0);
    float scale = 1.0;
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        p = abs(p) - float2(0.36 + 0.07 * sin(c.bassTime * 0.35 + fi), 0.2 + 0.06 * cos(c.midTime * 0.3 + fi * 0.7));
        p = rot(0.55 + 0.4 * vary(c, 2.0) + 0.14 * sin(c.time * 0.11 + fi * 1.3)) * p;
        p *= 1.38;
        scale *= 1.38;

        float s = spectrum(c, 0.03 + fi * 0.16);
        float d = length(p) * exp(-r0 * 0.8);
        d = abs(sin(d * 6.5 + c.flowTime * 1.1 + fi * 0.8)) / 6.5;
        float glow = pow(0.0105 / (d + 0.0012), 1.25);
        float3 tint = neon(r0 * 0.7 + fi * 0.19 + c.time * 0.05 + c.beatCount * 0.06 + vary(c, 3.0));
        col += tint * glow * (0.14 + 1.25 * s * s);
    }

    col *= 0.42 * smoothstep(2.3, 0.4, r0);

    // A ring of light breathing out with the beat, and petals that flash on snares
    float ringR = 0.15 + 1.5 * c.beatPhase;
    col += neon(c.beatCount * 0.13) * exp(-abs(r0 - ringR) * 22.0) * (1.0 - c.beatPhase) * 0.5 * step(0.5, c.bpm);
    col *= 1.0 + 0.6 * c.snap * smoothstep(0.2, 0.9, r0);
    col += float3(1.0, 0.7, 0.9) * 0.004 / (r0 * r0 + 0.004) * (c.bass + c.kick);

    // Deep background so the petals float over something
    float bg = fbm(rot(c.time * 0.03) * c.p * 1.6 + c.flowTime * 0.05);
    col += neon(bg + c.time * 0.02) * pow(bg, 3.0) * 0.12;
    return col;
}
