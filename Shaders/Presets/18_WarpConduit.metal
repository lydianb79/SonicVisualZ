// name: Warp Conduit
// Riding a bending energy conduit. The pipe curves away ahead of you, its cross-section
// morphs between round and polygonal, wall panels fire with the spectrum, and two ribbons of
// plasma spiral down the middle.

static float2 conduitPath(float z) {
    return float2(sin(z * 0.07) * 5.0 + sin(z * 0.023) * 6.0, cos(z * 0.05) * 4.0 + sin(z * 0.017) * 3.0);
}

// Returns distance to the wall; `sides` and `poly` shape the cross-section.
static float conduitMap(Ctx c, float3 p, float sides, float poly, float radius) {
    float2 q = p.xy - conduitPath(p.z);
    float r = length(q);
    float a = atan2(q.y, q.x);
    float seg = 6.28318 / sides;
    float rp = r * cos(gmod(a + seg * 0.5, seg) - seg * 0.5);
    float rr = mix(r, rp, poly);
    float rib = 0.14 * pow(0.5 + 0.5 * cos(p.z * 2.0944), 10.0);
    float sv = spectrum(c, 0.03 + abs(a) / 3.14159 * 0.78);
    return (radius - rr - rib - 0.3 * sv * sv) * 0.7;
}

float3 render(Ctx c) {
    float z = c.flowTime * 4.5 + c.bassTime * 0.8;
    float3 ro = float3(conduitPath(z), z);
    float3 fw = normalize(float3(conduitPath(z + 4.0), z + 4.0) - ro);
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    ro += 0.35 * (rt * sin(c.time * 0.23) + up * cos(c.time * 0.19));
    float2 sp = rot(c.time * 0.05 + vary(c, 5.0) * 3.0 + (conduitPath(z + 3.0).x - conduitPath(z - 3.0).x) * 0.08) * c.p;
    float3 rd = normalize(fw * (0.85 - 0.1 * c.kick) + rt * sp.x + up * sp.y);

    float sides = 3.0 + floor(pick(c, 1.0) * 5.99);
    float poly = smoothstep(0.35, 0.65, vary(c, 2.0));
    float radius = mix(1.7, 2.6, vary(c, 3.0));
    float hue = vary(c, 4.0);

    float3 col = float3(0.0);
    float t = 0.05;
    bool hit = false;
    for (int i = 0; i < 80; i++) {
        float3 pos = ro + rd * t;
        float d = conduitMap(c, pos, sides, poly, radius);

        // Plasma ribbons spiralling around the axis
        float2 q = pos.xy - conduitPath(pos.z);
        float ha = pos.z * 0.45 - c.flowTime * 2.0;
        float2 h1 = 0.75 * float2(cos(ha), sin(ha));
        float d1 = length(q - h1), d2 = length(q + h1);
        float stepLength = max(d, 0.04);
        float fogHere = exp(-t * 0.06);
        float flick = 0.6 + 0.4 * sin(pos.z * 3.0 - c.flowTime * 12.0);
        col += spectral(hue + 0.0 + pos.z * 0.01) * exp(-d1 * d1 * 70.0) * min(stepLength, 0.5) * fogHere * flick * (0.12 + 0.7 * c.mid);
        col += spectral(hue + 0.45 + pos.z * 0.01) * exp(-d2 * d2 * 70.0) * min(stepLength, 0.5) * fogHere * flick * (0.12 + 0.7 * c.treble);

        if (d < 0.003) { hit = true; break; }
        t += stepLength;
        if (t > 70.0) break;
    }

    if (hit) {
        float3 pos = ro + rd * t;
        float2 q = pos.xy - conduitPath(pos.z);
        float a = atan2(q.y, q.x);
        float fog = exp(-t * 0.06);

        // Panel grid on the wall
        float segs = 24.0;
        float2 g = float2(a / 6.28318 * segs, pos.z * 0.6667);
        float2 id = floor(g);
        float2 f = fract(g);
        float sx = abs(fract(id.x / segs) * 2.0 - 1.0);
        float sv = spectrum(c, 0.03 + sx * 0.78);
        float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
        float line = smoothstep(0.08, 0.0, edge);
        float panel = smoothstep(0.06, 0.14, edge);
        float flick = smoothstep(1.0 - sv * 1.1, 1.0 - sv * 0.7, hash21(id + floor(c.beatCount) * 5.0));
        float3 tint = spectral(hue + id.y * 0.02 + sx * 0.3);
        tint = mix(tint, tint * tint, 0.4);

        // Ribs glow; a pulse runs down the pipe on the beat
        float rib = pow(0.5 + 0.5 * cos(pos.z * 2.0944), 10.0);
        float pulse = exp(-abs(t - c.beatPhase * 45.0) * 0.3) * (1.0 - c.beatPhase) * step(0.5, c.bpm);

        float3 surf = tint * 0.012;
        surf += tint * line * (0.12 + 0.8 * sv + 1.0 * c.snap);
        surf += tint * panel * flick * (0.06 + 0.8 * sv * sv) * (0.4 + 0.6 * smoothstep(0.5, 0.1, edge));
        surf += mix(tint.zxy, float3(1.0), 0.2) * rib * rib * (0.1 + 0.5 * c.kick + 0.8 * pulse);
        surf += tint * pulse * 0.2;
        // Light from the plasma on the walls
        surf += spectral(hue + 0.2) * 0.02 * (c.mid + c.treble);
        col += surf * fog;
    }

    return col;
}
