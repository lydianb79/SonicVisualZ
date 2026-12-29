// name: Pulse Rings
// A circular spectrum analyser whose bars leave echoes that radiate into the dark.

float3 render(Ctx c) {
    float2 p = rot(c.time * 0.05 + vary(c, 2.0) * 6.28318) * c.p;
    float r = length(p);
    float k = c.dt * 60.0;

    // Echoes: pull the previous frame inward so its content moves out.
    float2 src = rot(0.004 * k) * (c.p * (1.0 - (0.012 + 0.02 * c.bass) * k));
    float3 col = feedback(c, p2uv(c, src)) * pow(0.87, k);
    col = float3(col.r * 0.97 + col.b * 0.03, col.g * 0.98 + col.r * 0.02, col.b);

    float a = atan2(p.x, p.y);
    float m = abs(a) / 3.14159;

    // Bars
    float bars = 48.0 + 24.0 * floor(pick(c, 1.0) * 2.99);    // 48, 72 or 96 bars
    float bi = floor(m * bars);
    float bf = fract(m * bars);
    float s = spectrum(c, 0.02 + (bi + 0.5) / bars * 0.82);
    float r0 = mix(0.2, 0.38, vary(c, 4.0)) + 0.04 * c.bass + 0.04 * c.kick;
    float len = 0.012 + s * 0.5;
    float px = 2.0 / c.res.y;
    float side = smoothstep(0.36, 0.28, abs(bf - 0.5));
    float inBar = side * smoothstep(r0 - px, r0 + px, r) * smoothstep(r0 + len + px, r0 + len - px, r);
    float along = saturate((r - r0) / max(len, 1e-3));
    float3 barCol = spectral(0.62 - m * 0.75 + c.time * 0.03 + vary(c, 3.0)) * (0.5 + 1.8 * along * along);
    col = mix(col, barCol * (0.35 + 0.8 * s), inBar);

    // Waveform ring inside
    float wx = abs(fract(a / 6.28318 + 0.5) * 2.0 - 1.0);
    float w = waveform(c, 0.05 + wx * 0.9);
    float wr = r0 - 0.06 + w * 0.035;
    col += float3(0.6, 0.9, 1.0) * pow(0.003 / (abs(r - wr) + 0.003), 1.6) * (0.4 + c.level);

    // Core
    float core = smoothstep(r0 - 0.08, 0.0, r) * step(r, r0);
    float3 coreCol = mix(float3(0.2, 0.3, 1.0), float3(1.0, 0.3, 0.7), 0.5 + 0.5 * sin(c.bassTime));
    col = mix(col, coreCol * core * core * (0.05 + 0.5 * c.bass + 0.9 * c.kick), step(r, r0 - 0.005));

    // Shockwave leaving the ring on every beat
    float shock = r0 + 1.6 * c.beatPhase;
    col += coreCol * exp(-abs(r - shock) * 90.0) * (1.0 - c.beatPhase) * (1.0 - c.beatPhase) * 0.12 * step(0.5, c.bpm);

    // Short inner bars for the highs, pointing at the centre
    float s2 = spectrum(c, 0.5 + (bi + 0.5) / bars * 0.45);
    float inLen = 0.01 + s2 * 0.09;
    float rin = r0 - 0.085;
    float inner = side * smoothstep(rin + px, rin - px, r) * smoothstep(rin - inLen - px, rin - inLen + px, r);
    col = mix(col, float3(0.7, 0.9, 1.0) * (0.3 + s2 + c.snap), inner);

    // Dust
    float2 dg = c.p * 26.0;
    float dr = hash21(floor(dg));
    col += step(0.992, dr) * smoothstep(0.3, 0.0, length(fract(dg) - 0.5)) * c.treble * 0.8;
    return col;
}
