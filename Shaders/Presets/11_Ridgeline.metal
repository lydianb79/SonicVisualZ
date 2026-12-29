// name: Ridgeline
// The music as a stack of glowing ridgelines: the newest moment in front, older ones
// receding behind it, each line hiding the ones it rises above.

float3 render(Ctx c) {
    float2 p = c.p;
    float3 col = float3(0.0);

    // Faint backdrop
    col += float3(0.04, 0.0, 0.09) * (1.0 - 0.4 * length(p));
    float2 sg = p * 34.0;
    float sr = hash21(floor(sg));
    col += step(0.985, sr) * smoothstep(0.3, 0.0, length(fract(sg) - 0.5)) * (0.25 + c.treble) * step(0.2, p.y);

    const int lines = 44;
    for (int i = lines - 1; i >= 0; i--) {
        float fi = float(i) / float(lines - 1);          // 0 = front (now), 1 = back (oldest)
        float depth = 1.0 / (1.0 + fi * mix(0.5, 2.4, vary(c, 3.0)));            // perspective: far lines shrink
        float base = mix(-0.78, 0.5, pow(fi, 0.75));
        float xn = p.x / (c.aspect * 0.92) / depth;      // -1..1 across the line
        float ax = abs(xn);
        if (ax > 1.0) continue;

        float envelope = pow(saturate(1.0 - ax), 0.7) * smoothstep(1.0, 0.85, ax);
        // Mirrored around the middle, or the whole spectrum from left to right
        float fx = mix(ax, xn * 0.5 + 0.5, step(0.5, pick(c, 1.0)));
        float h = history(c, 0.01 + fx * 0.8, fi * 0.95);
        h += 0.06 * (vnoise(float2(xn * 30.0, float(i) * 3.7 + c.time * 0.7)) - 0.5);
        float y = base + (0.03 + h * 0.62 * (0.5 + 0.5 * envelope) + 0.5 * h * h * envelope) * depth;

        float dy = p.y - y;
        // Everything below a line is hidden by it.
        if (dy < 0.0) col = float3(0.012, 0.0, 0.03) * (1.0 - fi);

        float3 tint = mix(float3(0.35, 0.95, 1.0), float3(1.0, 0.25, 0.8), smoothstep(0.0, 0.7, fi));
        tint = mix(tint, float3(0.4, 0.3, 1.0), smoothstep(0.6, 1.0, fi));
        float width = 0.0028 * (0.5 + depth);
        float glow = width / (abs(dy) + width);
        float fade = (1.0 - 0.75 * fi) * smoothstep(1.0, 0.9, ax);
        float front = i == 0 ? 1.6 + 1.5 * c.kick : 1.0;
        col += tint * glow * glow * fade * front * (0.55 + 1.8 * h);
    }

    // Reflection haze under the front line
    col += float3(0.2, 0.6, 1.0) * 0.02 / (abs(p.y + 0.8) + 0.05) * (0.3 + c.bass) * smoothstep(0.0, -0.2, p.y + 0.6);
    return hueShift(col, (vary(c, 2.0) - 0.5) * 3.4);
}
