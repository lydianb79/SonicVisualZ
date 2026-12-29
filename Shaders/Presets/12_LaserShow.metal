// name: Laser Show
// Front row at a concert: five laser heads fan their beams through the haze, each beam
// driven by its own band, with strobes on the snare and a crowd that jumps on the kick.

static float3 laserTint(float i, float scene) {
    return spectral(0.55 + i * 0.17 + scene * 0.23);
}

float3 render(Ctx c) {
    float2 p = c.p;
    float3 col = float3(0.0);
    float scene = floor(c.beatCount / 8.0);            // the look changes every eight beats
    float mode = hash11(scene + 2.0);

    // Haze that the beams light up
    float haze = 0.25 + 0.75 * fbm(p * 1.4 + float2(c.time * 0.08, -c.time * 0.05));

    for (int e = 0; e < 5; e++) {
        float fe = float(e);
        float2 origin = float2((fe - 2.0) * 0.38 * c.aspect, 1.06);
        float2 d = p - origin;
        float dist = length(d);
        float ang = atan2(d.x, -d.y);                  // 0 = straight down

        float3 tint = laserTint(fe * (mode > 0.5 ? 1.0 : 0.3), scene);
        float sweep = 0.55 * sin(c.bassTime * 0.7 + fe * (mode > 0.3 ? 1.3 : 0.0)) * (mode > 0.75 ? -1.0 : 1.0);
        float spread = 0.07 + 0.16 * (0.5 + 0.5 * sin(c.midTime * 0.5 + scene)) + 0.05 * c.kick;

        for (int b = 0; b < 7; b++) {
            float fb = float(b) - 3.0;
            float beamAng = sweep + fb * spread;
            float da = ang - beamAng;
            float s = spectrum(c, 0.03 + (fe * 7.0 + float(b)) / 35.0 * 0.8);
            float w = 0.0045 + 0.004 * s;
            float core = exp(-da * da / (w * w));
            float halo = exp(-da * da / (w * w * 30.0)) * 0.12;
            float falloff = 1.0 / (0.35 + dist * 0.9);
            col += tint * (core * 2.4 + halo) * (0.06 + 1.5 * s * s) * haze * falloff * step(0.03, dist);
        }
        // The laser head itself
        col += mix(tint, float3(1.0), 0.6) * 0.0012 / (dist * dist + 0.0006) * (0.4 + c.level);
    }

    // Strobe wash from the stage on snares
    col += float3(0.85, 0.9, 1.0) * c.snap * 0.07 * haze * smoothstep(-1.0, 1.0, p.y);
    // Floor wash
    col += laserTint(1.0, scene) * 0.08 * exp(-(p.y + 1.0) * 3.0) * (0.3 + c.bass);

    // Crowd silhouettes, two rows
    for (int row = 0; row < 2; row++) {
        float fr = float(row);
        float scale = 5.5 + fr * 2.5;
        float gx = p.x * scale + fr * 0.5;
        float id = floor(gx);
        float hsh = hash11(id + fr * 31.0);
        float jump = 0.035 * c.kick * step(0.3, hsh) + 0.01 * sin(c.time * 6.0 + hsh * 20.0) * c.level;
        float headY = -0.86 + 0.09 * fr + 0.05 * hsh + jump;
        float2 q = float2((fract(gx) - 0.5) / scale, p.y - headY);
        float head = length(q) - 0.045 / (1.0 + fr * 0.4);
        float body = max(abs(q.x) - 0.062 / (1.0 + fr * 0.4), q.y + 0.03);
        float sil = min(head, body);
        float mask = smoothstep(0.004, 0.0, sil);
        float rim = smoothstep(0.012, 0.0, abs(sil)) * step(0.0, sil);
        col = mix(col, float3(0.004, 0.0, 0.01), mask);
        col += laserTint(2.0, scene) * rim * 0.12 * (0.4 + c.level);
    }
    return col;
}
