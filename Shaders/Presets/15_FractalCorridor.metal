// name: Fractal Corridor
// Inside an endless fractal megastructure (a Menger sponge): square corridors within
// corridors, lit panels that follow the spectrum, and a flight that turns down a new
// corridor every few seconds.

static float spongeMap(float3 p) {
    float3 q = p / 6.0;
    float d = -1e5;
    float s = 1.0;
    for (int i = 0; i < 4; i++) {
        float3 a = fract(q * s * 0.5) * 2.0 - 1.0;
        s *= 3.0;
        float3 r = abs(1.0 - 3.0 * abs(a));
        float da = max(r.x, r.y), db = max(r.y, r.z), dc = max(r.z, r.x);
        d = max(d, (min(da, min(db, dc)) - 1.0) / s);
    }
    return d * 6.0;
}

float3 render(Ctx c) {
    const float LEG = 24.0, TURN = 7.0;
    float dist = c.flowTime * 3.0 + c.bassTime * 0.5;
    float k = floor(dist / LEG);
    float s = dist - k * LEG;

    float3 ro = flightPos(dist, k, LEG, TURN, 0.0);
    float3 fw = normalize(flightPos(dist + 3.5, k, LEG, TURN, 0.0) - ro);
    float turn = smoothstep(0.0, 1.0, saturate((s - (LEG - TURN - 2.0)) / (TURN + 2.0)));
    float3 upRef = normalize(mix(abs(flightAxis(k + 2.0, 0.0)), abs(flightAxis(k + 3.0, 0.0)), turn));
    float3 rt = normalize(cross(upRef, fw));
    float3 up = cross(fw, rt);
    ro += 0.35 * (rt * sin(c.time * 0.19) + up * cos(c.time * 0.15));
    float2 sp = rot(0.25 * sin(c.time * 0.08)) * c.p;
    float3 rd = normalize(fw * (1.05 - 0.1 * c.kick) + rt * sp.x + up * sp.y);

    float hue = mix(hash11(k * 3.1 + 2.0), hash11((k + 1.0) * 3.1 + 2.0), turn);
    float spread = mix(0.1 + 0.3 * hash11(k * 5.7), 0.1 + 0.3 * hash11((k + 1.0) * 5.7), turn);
    float3 ambient = spectral(hue + 0.15);

    float3 col = float3(0.0);
    float t = 0.05;
    float glow = 0.0;
    bool hit = false;
    for (int i = 0; i < 96; i++) {
        float d = spongeMap(ro + rd * t);
        glow += exp(-d * 2.5) * max(d, 0.03);
        if (d < 0.0015 + t * 0.0012) { hit = true; break; }
        t += max(d, 0.01);
        if (t > 80.0) break;
    }

    float fog = exp(-t * 0.035);
    float pulse = exp(-abs(t - c.beatPhase * 50.0) * 0.7) * (1.0 - c.beatPhase) * step(0.5, c.bpm);
    if (hit) {
        float3 pos = ro + rd * t;
        float2 e = float2(0.004, -0.004);
        float3 n = normalize(e.xyy * spongeMap(pos + e.xyy) + e.yyx * spongeMap(pos + e.yyx) +
                             e.yxy * spongeMap(pos + e.yxy) + e.xxx * spongeMap(pos + e.xxx));
        float ndv = saturate(dot(n, -rd));
        float ao = saturate(spongeMap(pos + n * 0.6) / 0.6);
        float crevice = 1.0 - saturate(spongeMap(pos + n * 0.12) / 0.12);

        // Colour and spectrum slice per 4-unit block (repeats every leg so turns are seamless)
        float3 id = floor((pos - n * 0.05) / 4.0);
        float f = fract((id.x + 2.0 * id.y + 3.0 * id.z) / 6.0);
        float sv = spectrum(c, 0.04 + f * 0.75);
        float3 tint = spectral(hue + f * spread + c.time * 0.015);
        tint = mix(tint, tint * tint, 0.4);

        // Lit panels on the walls
        float3 cell = floor((pos - n * 0.02) * 1.5);
        float3 cm = float3(gmod(cell.x, 36.0), gmod(cell.y, 36.0), gmod(cell.z, 36.0));
        float ph = hash21(cm.xy + cm.z * 7.13);
        float3 cf = fract((pos - n * 0.02) * 1.5);
        float inset = smoothstep(0.06, 0.12, min(min(cf.x, 1.0 - cf.x), min(min(cf.y, 1.0 - cf.y), min(cf.z, 1.0 - cf.z))) + 0.5 * max(abs(n.x), max(abs(n.y), abs(n.z))) - 0.44);
        float lit = step(1.0 - 0.12 - 0.5 * sv, ph) * inset;

        float3 surf = float3(0.02, 0.022, 0.035) * (0.2 + 0.8 * ndv) * ao;
        surf += tint * 0.05 * ao * ao * (0.3 + 0.7 * ndv);
        surf += tint * lit * (0.5 + 3.0 * sv * sv);
        surf += mix(tint.zxy, float3(1.0), 0.2) * crevice * (0.12 + 0.5 * c.kick + 0.3 * sv);
        surf += mix(tint, float3(1.0), 0.3) * pulse * (0.1 + 0.9 * lit) * 0.6;
        surf += float3(1.0) * pow(1.0 - ndv, 4.0) * 0.06 * (1.0 + 3.0 * c.snap);
        col = surf * fog;
    }
    col += ambient * glow * 0.0015 * (0.5 + c.level) + ambient * (1.0 - fog) * 0.03;

    float r = length(c.p);
    col += ambient * 0.006 / (r * r + 0.06) * (0.4 + c.level);
    return col;
}
