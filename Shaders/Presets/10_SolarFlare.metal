// name: Solar Flare
// A star whose surface boils with the bass and whose flares are the spectrum, wrapped around the limb.

static float3 fire(float x) {
    x = saturate(x);
    return float3(1.0, 0.35, 0.06) * x * 1.2 + float3(1.0, 0.75, 0.3) * x * x * x * 1.6 + float3(0.6, 0.8, 1.0) * pow(x, 8.0) * 1.5;
}

float3 render(Ctx c) {
    // Close-up or distant, centred or off to one side, depending on the section
    float2 p = c.p * mix(0.75, 1.5, vary(c, 2.0)) - float2((vary(c, 3.0) - 0.5) * 1.3, 0.0);
    float r = length(p);
    float a = atan2(p.y, p.x);
    float R = 0.4 + 0.02 * c.bass + 0.03 * c.kick;

    // Slow drift of the whole palette: orange star, sometimes magenta, sometimes blue
    float hue = vary(c, 1.0);
    float3 col = float3(0.0);

    // Background stars
    float2 sg = p * 38.0;
    float sr = hash21(floor(sg));
    col += step(0.98, sr) * smoothstep(0.3, 0.0, length(fract(sg) - 0.5)) * (0.4 + c.treble) * smoothstep(R, R + 0.6, r);

    // Corona: spectrum as flare length around the limb
    float m = abs(a) / 3.14159;
    float s = spectrum(c, 0.02 + m * 0.8);
    float sWide = 0.5 * s + 0.25 * (spectrum(c, 0.02 + saturate(m - 0.03) * 0.8) + spectrum(c, 0.02 + saturate(m + 0.03) * 0.8));
    float flareLen = 0.05 + 0.4 * sWide * sWide + 0.08 * c.kick;
    float h = max(r - R, 0.0);
    float streaks = fbm(float2(a * 7.0 + 0.6 * sin(r * 6.0 - c.flowTime), r * 3.5 - c.flowTime * 0.9));
    float fine = fbm(float2(a * 28.0, r * 9.0 - c.flowTime * 2.0));
    float corona = exp(-h / flareLen) * (0.35 + 1.3 * streaks * streaks) * (0.6 + 0.8 * fine);
    col += fire(corona * 0.75) * smoothstep(R - 0.01, R + 0.01, r);

    // Outer glow
    col += float3(1.0, 0.4, 0.1) * 0.008 / (h * h + 0.03) * (0.4 + c.level) * smoothstep(R - 0.02, R, r);

    // Surface
    if (r < R) {
        float z = sqrt(R * R - r * r);
        float2 suv = p / (z + R) * 2.2;
        float t = c.flowTime * 0.12;
        float2 warp = float2(fbm(suv * 3.0 + t), fbm(suv * 3.0 - t + 4.7));
        float cells = fbm(suv * 6.0 + warp * 1.8 + float2(c.time * 0.03, 0.0));
        float spots = smoothstep(0.62, 0.8, fbm(suv * 2.0 - t * 0.5 + 9.0));
        float heat = 0.12 + 0.85 * cells - 0.45 * spots + 0.14 * c.bass + 0.16 * c.kick;
        float limb = pow(z / R, 0.45);
        float3 surf = fire(heat * limb) * 0.85;
        // Bright rim where the corona begins
        surf += float3(1.0, 0.6, 0.25) * pow(1.0 - z / R, 3.0) * 0.7;
        col = surf;
    }

    // Shockwave on the beat
    float ring = R + 1.4 * c.beatPhase;
    col += float3(1.0, 0.6, 0.3) * exp(-abs(r - ring) * 30.0) * (1.0 - c.beatPhase) * 0.35 * step(0.5, c.bpm);

    // Apply the palette drift
    float3 magenta = float3(col.r, col.b * 0.6 + col.g * 0.25, col.g * 0.9 + col.r * 0.25);
    float3 blue = float3(col.b + col.g * 0.3, col.g * 0.85, col.r);
    float3 outCol = mix(col, magenta, smoothstep(0.45, 0.7, hue));
    outCol = mix(outCol, blue, smoothstep(0.8, 0.98, hue));
    return outCol;
}
