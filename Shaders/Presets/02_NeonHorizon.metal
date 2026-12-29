// name: Neon Horizon
// Retro sunset: a striped sun, ridges drawn from the last seconds of music, and an endless grid.

float3 render(Ctx c) {
    float2 p = c.p;
    float hz = -0.14;
    float3 col;

    float2 sunPos = float2((vary(c, 3.0) - 0.5) * 1.0, 0.26);
    float sunR = 0.44 + 0.03 * c.bass + 0.03 * c.kick;
    float sy = (p.y - sunPos.y) / sunR;
    float3 sunCol = mix(float3(1.0, 0.18, 0.55), float3(1.0, 0.85, 0.2), saturate(sy * 0.5 + 0.5)) * 1.0;

    if (p.y > hz) {
        float t = p.y - hz;
        col = mix(float3(0.3, 0.03, 0.22), float3(0.01, 0.0, 0.05), pow(saturate(t / 1.05), 0.55));

        // Stars
        float2 sg = p * 42.0;
        float2 sid = floor(sg);
        float sr = hash21(sid);
        float star = step(0.975, sr) * smoothstep(0.32, 0.0, length(fract(sg) - 0.5));
        star *= 0.5 + 0.5 * sin(c.time * 3.0 + sr * 100.0);
        col += star * smoothstep(0.15, 0.7, t) * (0.8 + 3.0 * c.treble);

        // Sun
        float sd = length(p - sunPos);
        float sunMask = smoothstep(sunR, sunR - 0.008, sd);
        float cut = saturate(0.2 - sy) * 0.5;
        float band = fract(sy * 7.0 - c.time * 0.25);
        sunMask *= smoothstep(cut, cut + 0.05, band);
        col = mix(col, sunCol, sunMask);
        col += float3(1.0, 0.25, 0.5) * 0.05 / (sd * sd * 3.0 + 0.25) * (0.7 + 1.2 * c.bass);
        // Halo that expands from the sun on every beat
        float halo = sunR + 0.9 * c.beatPhase;
        col += float3(1.0, 0.4, 0.8) * exp(-abs(sd - halo) * 28.0) * (1.0 - c.beatPhase) * 0.35 * step(0.5, c.bpm);

        // Thin clouds drifting across the sky, lit from behind
        float cloud = fbm(float2(p.x * 1.6 + c.time * 0.03, p.y * 7.0));
        float cloudBand = smoothstep(0.52, 0.75, cloud) * smoothstep(0.02, 0.3, t) * smoothstep(0.95, 0.5, t);
        col = mix(col, float3(0.55, 0.12, 0.42) + sunCol * 0.25 * exp(-sd * 2.0), cloudBand * 0.55);

        // A shooting star now and then, on a snare
        float sid2 = floor(c.time * 0.5);
        float2 sp = float2(hash11(sid2) * 2.6 - 1.3, 0.55 + 0.35 * hash11(sid2 + 5.0));
        float sprog = fract(c.time * 0.5) * 1.6;
        float2 sq = p - sp - float2(-1.0, -0.35) * sprog;
        float trail = smoothstep(0.35, 0.0, sq.x) * step(0.0, sq.x) * exp(-abs(sq.y - sq.x * 0.35) * 260.0);
        col += float3(0.9, 0.95, 1.0) * trail * step(0.6, hash11(sid2 + 9.0)) * smoothstep(1.0, 0.6, sprog) * 1.5;

        // Ridges: each layer is the spectrum a moment further into the past.
        float sx = saturate(1.0 - abs(p.x) / c.aspect);
        for (int i = 5; i >= 0; i--) {
            float fi = float(i);
            float h = history(c, sx * 0.85, fi * 0.11);
            float edgeLift = 0.25 + 0.75 * smoothstep(0.75, 0.0, sx);
            float ridge = hz + 0.02 + fi * 0.035 + h * (0.62 - fi * 0.06) * edgeLift;
            float dy = p.y - ridge;
            float depthFade = 1.0 - fi * 0.13;
            if (dy < 0.0) col = mix(float3(0.05, 0.0, 0.1), float3(0.14, 0.02, 0.2), fi / 5.0) * (0.5 + 0.6 * exp(dy * 9.0));
            float3 lineCol = mix(float3(0.2, 0.9, 1.0), float3(1.0, 0.2, 0.8), fi / 5.0);
            col += lineCol * (0.0035 / (abs(dy) + 0.0035)) * depthFade * (0.5 + 1.6 * h);
        }
    } else {
        // Grid floor
        float dy = hz - p.y;
        float depth = 0.32 / (dy + 0.0005);
        // The road bends left or right in some sections.
        float bend = (vary(c, 2.0) - 0.5) * 0.05;
        float2 g = float2((p.x * depth + bend * depth * depth) * 1.7, depth + c.flowTime * 1.8);
        float2 gf = abs(fract(g) - 0.5);
        float px = 2.0 / c.res.y;
        float wx = 0.025 + depth * 1.7 * px * 1.5;
        float wz = 0.025 + depth * depth / 0.32 * px * 1.5;
        float lx = smoothstep(wx, 0.0, 0.5 - gf.x) * (0.025 / wx);
        float lz = smoothstep(wz, 0.0, 0.5 - gf.y) * (0.025 / wz);
        float fade = exp(-depth * 0.07);

        col = float3(0.02, 0.0, 0.05);
        float3 gridCol = mix(float3(1.0, 0.15, 0.75), float3(0.2, 0.7, 1.0), saturate(dy * 1.4));
        float pulse = pow(saturate(sin(g.y * 0.8 - c.bassTime * 3.0) * 0.5 + 0.5), 6.0);
        col += gridCol * max(lx, lz) * (0.9 + 1.8 * c.bass + 2.0 * pulse * c.level) * fade * 0.9;

        // A wave of light rolls in from the horizon on every beat
        float roll = mix(12.0, 0.3, c.beatPhase);
        col += gridCol * exp(-abs(depth - roll) * (0.6 + 4.0 * c.beatPhase)) * (1.0 - c.beatPhase) * 0.45 * step(0.5, c.bpm);

        // Sun shimmering on the floor
        float refl = exp(-abs(p.x - sunPos.x) * 2.6) * exp(-dy * 2.2);
        float shimmer = 0.6 + 0.4 * sin(depth * 6.0 + c.time * 2.0);
        col += sunCol * refl * shimmer * 0.22;
    }

    col += float3(1.0, 0.3, 0.75) * 0.006 / (abs(p.y - hz) + 0.01) * (0.6 + c.level);
    // Dusk pink, amber or midnight blue depending on the section
    return hueShift(col, (vary(c, 1.0) - 0.5) * 2.4);
}
