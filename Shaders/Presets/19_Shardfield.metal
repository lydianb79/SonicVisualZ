// name: Shardfield
// Drifting through an endless field of slowly tumbling crystals. Each crystal glows with its
// own band; from section to section they morph between shards, cubes and orbs.

static float2 driftPath(float z) {
    return float2(sin(z * 0.05) * 4.0 + sin(z * 0.021) * 3.0, cos(z * 0.037) * 3.0);
}

static float shardHash(float3 id) {
    return hash21(id.xy + id.z * 13.7);
}

static float shardMap(Ctx c, float3 p, float morph) {
    float3 id = floor(p / 6.0 + 0.5);
    float3 l = p - id * 6.0;
    float3 edge3 = 3.0 - abs(l);
    float edge = min(edge3.x, min(edge3.y, edge3.z));

    float h = shardHash(id);
    // Scatter: only some cells hold a crystal, each nudged off the grid.
    float3 offset = (float3(hash22(id.xy + id.z * 7.7), hash11(h * 57.0)) - 0.5) * 1.8;
    l -= offset;
    float3 centre = id * 6.0 + offset;
    float clear = smoothstep(2.2, 4.5, length(centre.xy - driftPath(centre.z))) * step(0.5, hash11(h * 23.0 + 0.3));
    float size = (0.5 + 0.8 * h) * clear * (0.85 + 0.3 * c.bass);

    float ang = c.flowTime * 0.35 * (h - 0.5) * 2.0 + h * 6.28318;
    l.xz = rot(ang) * l.xz;
    l.xy = rot(ang * 0.7 + 1.0) * l.xy;
    l.y *= 0.62;                                           // elongated

    float octa = (abs(l.x) + abs(l.y) + abs(l.z) - size) * 0.5;
    float cube = max(abs(l.x), max(abs(l.y), abs(l.z))) - size * 0.55;
    float orb = length(l) - size * 0.62;
    float d = morph < 0.5 ? mix(octa, cube, smoothstep(0.0, 0.5, morph) ) : mix(cube, orb, smoothstep(0.5, 1.0, morph));
    // Never step further than into the neighbouring cell.
    return min(d * 0.8, edge + 0.6);
}

static float3 shardSky(Ctx c, float3 rd, float hue) {
    float3 col = mix(float3(0.004, 0.0, 0.015), spectral(hue + 0.6) * 0.035, pow(saturate(rd.y * 0.5 + 0.5), 2.0));
    float neb = fbm(rd.xy * 2.0 + rd.z + c.time * 0.01);
    col += spectral(hue + neb * 0.5) * pow(neb, 4.0) * 0.3 * (0.5 + c.level);
    float2 sg = float2(atan2(rd.x, rd.z), rd.y) * 50.0;
    float sr = hash21(floor(sg));
    col += step(0.985, sr) * smoothstep(0.3, 0.0, length(fract(sg) - 0.5)) * (0.5 + 2.0 * c.treble);
    return col;
}

float3 render(Ctx c) {
    float z = c.flowTime * 2.6 + c.bassTime * 0.5;
    float3 ro = float3(driftPath(z), z);
    float3 fw = normalize(float3(driftPath(z + 5.0), z + 5.0) - ro);
    // Each section looks off in a different direction as it drifts.
    fw = normalize(fw + float3((vary(c, 4.0) - 0.5) * 0.9, (vary(c, 5.0) - 0.5) * 0.7, 0.0));
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    float2 sp = rot(c.time * 0.04 + vary(c, 6.0) * 2.0) * c.p;
    float3 rd = normalize(fw * (1.25 - 0.1 * c.kick) + rt * sp.x + up * sp.y);

    float morph = vary(c, 1.0);
    float hue = vary(c, 2.0);

    float3 sky = shardSky(c, rd, hue);
    float3 col = sky;
    float t = 0.1;
    float glow = 0.0;
    bool hit = false;
    for (int i = 0; i < 110; i++) {
        float d = shardMap(c, ro + rd * t, morph);
        glow += exp(-d * 2.2) * max(d, 0.03) * exp(-t * 0.04);
        if (d < 0.002 + t * 0.001) { hit = true; break; }
        t += d;
        if (t > 85.0) break;
    }

    if (hit) {
        float3 pos = ro + rd * t;
        float2 e = float2(0.004, -0.004);
        float3 n = normalize(e.xyy * shardMap(c, pos + e.xyy, morph) + e.yyx * shardMap(c, pos + e.yyx, morph) +
                             e.yxy * shardMap(c, pos + e.yxy, morph) + e.xxx * shardMap(c, pos + e.xxx, morph));
        float3 id = floor(pos / 6.0 + 0.5);
        float h = shardHash(id);
        float sv = spectrum(c, 0.03 + h * 0.8);
        float3 tint = spectral(hue + h * 0.5);
        tint = mix(tint, tint * tint, 0.35);

        float ndv = saturate(dot(n, -rd));
        float fres = pow(1.0 - ndv, 3.0);
        float3 refl = reflect(rd, n);
        float3 env = shardSky(c, refl, hue);
        float spec = pow(saturate(dot(refl, normalize(float3(0.4, 0.8, 0.3)))), 40.0) + pow(saturate(dot(refl, normalize(float3(-0.6, -0.3, 0.5)))), 24.0) * 0.6;
        float pulse = exp(-abs(t - c.beatPhase * 55.0) * 0.25) * (1.0 - c.beatPhase) * step(0.5, c.bpm);

        // Glassy body lit from within by its band
        float inner = 0.1 + 2.6 * sv * sv + 1.4 * pulse;
        float3 surf = tint * inner * (0.25 + 0.75 * ndv * ndv);
        surf += env * (0.5 + 3.0 * fres);
        surf += mix(tint, float3(1.0), 0.6) * (spec * (1.0 + 2.0 * c.snap) + fres * (0.25 + 0.6 * c.kick));
        col = mix(sky, surf, exp(-t * 0.022));
    }
    col += spectral(hue + 0.25) * glow * 0.004 * (0.3 + c.level);
    return col;
}
