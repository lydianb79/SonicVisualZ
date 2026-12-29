// name: Hyperdrive
// A neon tunnel: wall panels light up with the spectrum, speed lines streak past,
// and every beat sends a shockwave from the far end toward you.

float3 render(Ctx c) {
    float2 p = rot(0.35 * sin(c.time * 0.17) + (vary(c, 4.0) - 0.5) * 2.0) * c.p;
    p += 0.2 * float2(sin(c.time * 0.31), cos(c.time * 0.23));
    // Some sections the tunnel is round, some it squares off.
    float shape = mix(2.0, 7.0, smoothstep(0.55, 0.85, vary(c, 1.0)));
    float r = pow(pow(abs(p.x), shape) + pow(abs(p.y), shape), 1.0 / shape);
    float a = atan2(p.y, p.x);

    float z = 0.55 / (r + 0.015);
    float travel = c.flowTime * 2.4;
    float segs = 28.0;
    float twist = a / 6.28318 + 0.07 * sin(z * 0.35 + c.time * 0.4) + c.time * 0.015 + z * 0.05 * (vary(c, 2.0) - 0.5);

    float2 g = float2(twist * segs, z * 1.6 + travel);
    float2 id = floor(g);
    float2 f = fract(g);

    // Each angular column listens to one slice of the spectrum (mirrored so it wraps cleanly).
    float sx = abs(fract(id.x / segs) * 2.0 - 1.0);
    float s = spectrum(c, 0.02 + sx * 0.8);

    float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
    float line = smoothstep(0.07, 0.0, edge);
    float panel = smoothstep(0.05, 0.12, edge);

    float rnd = hash21(id);
    float flick = smoothstep(1.0 - s * 1.15, 1.0 - s * 0.75, hash21(id + floor(c.beatCount) * 7.0));
    // Panels are brightest at their rim, like lit glass.
    float glass = 0.35 + 0.65 * smoothstep(0.5, 0.1, edge) + 0.25 * step(0.5, fract(f.y * 6.0));
    float glowPanel = panel * flick * pow(s, 1.3) * (0.5 + rnd) * glass;

    float3 tint = neon(id.y * 0.06 + sx * 0.7 + c.time * 0.05 + vary(c, 3.0));
    float3 col = tint * (line * (0.2 + 1.6 * s + 1.5 * c.snap) + glowPanel * 1.5);

    // Hoops
    float ring = pow(saturate(sin(z * 1.6 + travel) * 0.5 + 0.5), 40.0);
    col += tint.zxy * ring * (0.3 + 1.2 * c.kick);

    // Beat shockwave travelling from the vanishing point to the camera
    float wavePos = mix(9.0, 0.2, c.beatPhase);
    float wave = exp(-abs(z - wavePos) * 1.8) * (1.0 - c.beatPhase);
    col += mix(tint, float3(1.0), 0.4) * wave * 1.4 * step(0.5, c.bpm + c.beat * 100.0);

    float fog = exp(-z * 0.2);
    col *= fog * smoothstep(0.0, 0.12, r);

    // Speed lines
    float cells = 90.0;
    float ca = a / 6.28318 * cells;
    float cid = floor(ca);
    float ch = hash11(cid + 3.0);
    float zz = fract(0.9 / (r + 0.1) * 0.25 - travel * 0.1 * (0.5 + ch) + ch * 7.0);
    float streak = pow(zz, 8.0) * smoothstep(0.5, 0.0, abs(fract(ca) - 0.5) * 2.2) * step(0.55, ch);
    col += float3(0.7, 0.85, 1.0) * streak * smoothstep(0.1, 0.6, r) * (0.25 + 1.6 * c.level);

    // The light at the end
    float3 core = mix(float3(0.5, 0.8, 1.0), float3(1.0, 0.5, 0.9), 0.5 + 0.5 * sin(c.time * 0.3));
    col += core * (0.008 / (r * r + 0.006)) * (0.3 + 0.7 * c.bass + 1.3 * c.kick);
    // Soft god rays from the core
    float rays = pow(0.5 + 0.5 * sin(a * 9.0 + c.time * 0.7 + sin(a * 4.0 - c.time)), 3.0);
    col += core * rays * 0.05 / (r + 0.25) * (0.3 + c.bass);
    return col;
}
