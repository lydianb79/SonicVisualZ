// name: Spiral Galaxy
// A galaxy seen at a tilt, turning with the bass. Rings of the spectrum travel out through
// the arms, and star-forming regions flare on the highs.

float3 render(Ctx c) {
    // Tilt the disc
    float2 p = rot(vary(c, 3.0) * 3.14159 + 0.1 * sin(c.time * 0.05)) * c.p;
    float2 q = float2(p.x, p.y * (mix(1.25, 2.7, vary(c, 2.0)) + 0.2 * sin(c.time * 0.07))) * (0.95 - 0.05 * c.kick);
    float r = length(q);
    float a = atan2(q.y, q.x);
    float spin = c.bassTime * 0.12 + c.time * 0.03;

    // Two logarithmic arms with noisy edges
    float arms = 2.0 + floor(pick(c, 1.0) * 2.99);            // two, three or four arms
    float armPhase = a * arms - spin * arms + log(r + 0.03) * 5.2;
    float2 rq = rot(-spin) * q;
    float dust = fbm(rq * 5.0 + 3.0);
    float fine = fbm(rq * 14.0);
    float arm = pow(0.5 + 0.5 * cos(armPhase + (dust - 0.5) * 2.5), 2.5);
    float disc = exp(-r * 2.3);
    float density = arm * disc * (0.5 + fine) * smoothstep(0.03, 0.25, r);

    // The spectrum as rings moving outward from the core
    float s = spectrum(c, saturate(r * 0.85));
    float boost = 0.45 + 2.2 * s * s;

    float3 armCol = mix(float3(0.35, 0.5, 1.0), float3(0.75, 0.4, 1.0), dust);
    float3 col = armCol * density * boost * 2.2;

    // Star-forming regions: pink knots along the arms
    float knots = smoothstep(0.68, 0.9, fbm(rq * 9.0 + 11.0)) * arm * disc;
    col += float3(1.0, 0.25, 0.5) * knots * (1.2 + 5.0 * c.treble + 4.0 * c.snap);

    // Dark dust lanes on the inside of each arm
    float lane = pow(0.5 + 0.5 * cos(armPhase + 1.1 + (dust - 0.5) * 2.5), 6.0);
    col *= 1.0 - 0.6 * lane * smoothstep(1.2, 0.2, r);

    // Core
    float3 coreCol = float3(1.0, 0.82, 0.55);
    col += coreCol * (exp(-r * r * 55.0) * (1.5 + 1.5 * c.kick) + exp(-r * 7.0) * 0.5 * (0.6 + c.bass));

    // Stars, denser where the arms are
    for (int i = 0; i < 2; i++) {
        float fi = float(i);
        float2 sg = rq * (46.0 + 40.0 * fi) + fi * 17.0;
        float2 id = floor(sg);
        float h = hash21(id);
        float2 o = (hash22(id) - 0.5) * 0.6;
        float d = length(fract(sg) - 0.5 - o);
        float chance = 0.04 + 0.5 * density + 0.25 * disc;
        float tw = 0.6 + 0.4 * sin(c.time * 3.0 + h * 60.0);
        float star = step(1.0 - chance, h) * smoothstep(0.22, 0.0, d) * tw;
        col += mix(float3(0.7, 0.8, 1.0), float3(1.0, 0.8, 0.6), hash11(h * 31.0)) * star * (0.5 + 1.5 * c.treble) * 0.9;
    }

    // Field stars and a faint halo behind everything
    float2 fg = c.p * 30.0;
    float fh = hash21(floor(fg));
    col += step(0.988, fh) * smoothstep(0.3, 0.0, length(fract(fg) - 0.5)) * 0.5;
    col += float3(0.15, 0.1, 0.35) * exp(-length(c.p) * 1.4) * 0.25;

    // Beat ripple through the disc
    float ring = 1.3 * c.beatPhase;
    col += armCol * exp(-abs(r - ring) * 26.0) * (1.0 - c.beatPhase) * disc * 2.5 * step(0.5, c.bpm);
    return hueShift(col, (vary(c, 4.0) - 0.5) * 2.4);
}
