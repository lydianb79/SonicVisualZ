// name: Soundscape
// The last two seconds of music as a glowing wireframe canyon: bass builds the walls,
// treble ripples down the middle, and every moment rolls off toward the horizon.

static float terrain(Ctx c, float2 xz) {
    float ax = abs(xz.x);
    float f = saturate(1.0 - ax / mix(5.0, 9.5, vary(c, 2.0)));
    // Blend neighbouring moments so the canyon walls are smooth rather than slabs.
    float age = xz.y / 42.0;
    float h = 0.5 * history(c, f * 0.88, age) + 0.25 * history(c, f * 0.88, age - 0.012) + 0.25 * history(c, f * 0.88, age + 0.012);
    return h * h * 2.6 * (0.25 + 0.75 * smoothstep(0.0, 2.5, ax));
}

float3 render(Ctx c) {
    // Skimming the floor in some sections, high above the canyon in others
    float3 ro = float3(0.35 * sin(c.time * 0.2) + (vary(c, 4.0) - 0.5) * 2.0, mix(0.8, 2.3, vary(c, 1.0)) + 0.1 * sin(c.time * 0.33), 0.0);
    float3 ta = float3(0.0, 0.55, 10.0);
    float3 fw = normalize(ta - ro);
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    float3 rd = normalize(fw * 1.5 + rt * c.p.x + up * c.p.y);

    // Sky
    float sky = saturate(rd.y * 2.5);
    float3 horizon = mix(float3(0.9, 0.2, 0.6), float3(0.2, 0.5, 1.0), 0.5 + 0.5 * sin(c.time * 0.07));
    float3 col = mix(horizon * (0.16 + 0.25 * c.level), float3(0.01, 0.0, 0.04), pow(sky, 0.45));
    float2 moonP = float2(rd.x / rd.z, rd.y / rd.z) - float2(0.0, 0.2);
    float moon = length(moonP);
    col += horizon * 0.006 / (moon * moon + 0.012) * (0.6 + 1.5 * c.bass);
    float2 sg = float2(atan2(rd.x, rd.z), rd.y) * 60.0;
    float sr = hash21(floor(sg));
    col += step(0.985, sr) * smoothstep(0.3, 0.0, length(fract(sg) - 0.5)) * sky * (0.6 + 2.0 * c.treble);

    // March the height field
    float t = 0.2;
    float prevT = t;
    float prevD = 1.0;
    bool hit = false;
    for (int i = 0; i < 160; i++) {
        float3 pos = ro + rd * t;
        if (pos.z > 41.0 || pos.y > 3.2) break;
        float d = pos.y - terrain(c, pos.xz);
        if (d < 0.0) {
            t = mix(prevT, t, prevD / (prevD - d));
            hit = true;
            break;
        }
        prevT = t;
        prevD = d;
        t += max(0.02, d * 0.22) + t * 0.005;
    }

    if (hit) {
        float3 pos = ro + rd * t;
        float h = terrain(c, pos.xz);
        float rows = pos.z / 42.0 * 125.0 - c.histPhase;
        float cols = pos.x * 2.2;
        float px = 2.0 / c.res.y;
        float w = 0.035 + t * px * 6.0;
        float gr = abs(fract(rows / 3.0 + 0.5) - 0.5) * 3.0;
        float gc = abs(fract(cols + 0.5) - 0.5);
        float lineR = smoothstep(w * 3.0, 0.0, gr) * (0.035 / w);
        float lineC = smoothstep(w, 0.0, gc) * (0.035 / w);
        float wire = max(lineR, lineC);

        float3 low = float3(0.05, 0.2, 0.9);
        float3 midc = float3(0.95, 0.15, 0.75);
        float3 high = float3(1.0, 0.85, 0.3);
        float hh = saturate(h / 1.6);
        float3 tint = mix(mix(low, midc, smoothstep(0.0, 0.45, hh)), high, smoothstep(0.45, 1.0, hh));

        float3 surf = tint * (0.03 + 0.14 * hh);
        surf += tint * wire * (0.6 + 1.6 * hh + 1.2 * c.kick * exp(-pos.z * 0.15));
        // A band of light sweeps down the canyon on every beat
        float sweep = exp(-abs(pos.z - 40.0 * c.beatPhase) * 0.5) * (1.0 - c.beatPhase) * step(0.5, c.bpm);
        surf += tint * wire * sweep * 2.0 + float3(0.8, 0.9, 1.0) * wire * sweep * 0.5;
        float fog = exp(-t * 0.055);
        col = mix(col, surf, fog);
    }
    return hueShift(col, (vary(c, 3.0) - 0.5) * 2.6);
}
