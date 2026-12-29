// name: Megacity
// Night flight between endless towers. Every tower is a level meter for its own band - its
// windows light up floor by floor - while traffic streams along the avenues and the flight
// swings left or right at the intersections.

constant float BLOCK = 10.0;

static float cityMap(float3 p) {
    float2 l = abs(fract(p.xz / BLOCK) * BLOCK - BLOCK * 0.5);
    float2 q = l - 3.0;
    float box = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
    float ledge = 0.07 * smoothstep(0.42, 0.5, abs(fract(p.y / 2.5) - 0.5));
    return (box - ledge) * 0.85;
}

// Lights of the traffic on two levels: returns (along-x lanes, along-z lanes)
static float2 traffic(float3 p, float time) {
    float zl = abs(fract(p.z / BLOCK + 0.5) - 0.5) * BLOCK;
    float xl = abs(fract(p.x / BLOCK + 0.5) - 0.5) * BLOCK;
    float2 a = float2(zl - 0.9, p.y + 3.0);
    float2 b = float2(xl - 0.9, p.y - 3.5);
    float dotsA = pow(0.5 + 0.5 * sin(p.x * 1.25664 - time * 5.0), 10.0);
    float dotsB = pow(0.5 + 0.5 * sin(p.z * 1.25664 + time * 4.0), 10.0);
    return float2(exp(-dot(a, a) * 40.0) * dotsA, exp(-dot(b, b) * 40.0) * dotsB);
}

float3 render(Ctx c) {
    const float LEG = 30.0, TURN = 7.0;
    float dist = c.flowTime * 3.2 + c.bassTime * 0.5;
    float k = floor(dist / LEG);
    float s = dist - k * LEG;

    float altitude = (vary(c, 1.0) - 0.5) * 9.0 + 0.6 * sin(c.time * 0.13);
    float3 ro = flightPos(dist, k, LEG, TURN, 1.0);
    float3 ahead = flightPos(dist + 4.0, k, LEG, TURN, 1.0);
    float3 fw = normalize(ahead - ro + float3(0.0, (vary(c, 2.0) - 0.5) * 2.4, 0.0));
    ro.y += altitude;
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    ro += 0.4 * rt * sin(c.time * 0.17);

    // Bank into the turns
    float turnProgress = saturate((s - (LEG - TURN - 1.0)) / (TURN + 1.0));
    float side = cross(flightAxis(k, 1.0), flightAxis(k + 1.0, 1.0)).y;
    float2 sp = rot(side * sin(turnProgress * 3.14159) * 0.3) * c.p;
    float3 rd = normalize(fw * (1.2 - 0.1 * c.kick) + rt * sp.x + up * sp.y);

    float hue = vary(c, 3.0);
    float3 hazeLow = spectral(hue + 0.05) * 0.5 + float3(0.25, 0.08, 0.02);
    float3 hazeHigh = float3(0.01, 0.02, 0.07);
    float3 haze = mix(hazeLow * 0.16, hazeHigh, smoothstep(-0.5, 0.5, rd.y)) * (0.6 + 0.8 * c.level);

    float3 lights = float3(0.0);
    float t = 0.05;
    bool hit = false;
    for (int i = 0; i < 90; i++) {
        float3 pos = ro + rd * t;
        float d = cityMap(pos);
        float stepLength = max(d, 0.03);
        float2 tr = traffic(pos, c.flowTime);
        float fogHere = exp(-t * 0.03);
        lights += (float3(1.0, 0.15, 0.1) * tr.x + float3(0.6, 0.85, 1.0) * tr.y) * min(stepLength, 0.6) * fogHere * (1.5 + 2.5 * c.level);
        if (d < 0.002 + t * 0.001) { hit = true; break; }
        t += stepLength;
        if (t > 110.0) break;
    }

    float fog = exp(-t * 0.03);
    float3 col = haze;
    if (hit) {
        float3 pos = ro + rd * t;
        float2 bid = floor(pos.xz / BLOCK);
        float2 bm = float2(gmod(bid.x, 3.0), gmod(bid.y, 3.0));
        float bh = hash21(bm + 3.0);
        float2 l = fract(pos.xz / BLOCK) * BLOCK - BLOCK * 0.5;
        bool xFace = abs(l.x) > abs(l.y);
        float u = xFace ? l.y : l.x;
        float v = pos.y;
        float3 n = xFace ? float3(sign(l.x), 0, 0) : float3(0, 0, sign(l.y));
        float ndv = saturate(dot(n, -rd));

        // Windows
        float2 w = float2(u / 0.5, v / 0.8);
        float2 wid = floor(w);
        float2 wf = fract(w);
        float win = smoothstep(0.1, 0.18, wf.x) * smoothstep(0.9, 0.82, wf.x) * smoothstep(0.18, 0.26, wf.y) * smoothstep(0.88, 0.8, wf.y);
        float wh = hash21(wid + bm * 17.0 + (xFace ? 3.0 : 9.0));
        float sv = spectrum(c, 0.03 + bh * 0.8);
        // Level meter: floors light up from far below to above the camera with the band
        float level = (v - ro.y + 16.0) / 30.0;
        float vu = smoothstep(sv + 0.02, sv - 0.02, level) * step(0.0, level);
        float lit = step(0.8, wh) * 0.25 + vu * step(0.4, wh) * (0.35 + 0.65 * hash11(wh * 91.0));
        float3 tint = spectral(hue + bh * 0.45);
        float3 warm = mix(float3(1.0, 0.72, 0.38), float3(0.45, 0.8, 1.0), step(0.5, hash11(bh * 7.0 + wid.y * 0.37)));
        float3 glassCol = mix(warm, tint, 0.35 + 0.5 * vu) * (0.35 + 1.5 * vu * (0.4 + sv));

        float3 surf = float3(0.012, 0.015, 0.03) * (0.3 + 0.7 * ndv);
        surf += win * lit * glassCol;
        // The top lit floor of each meter is a bright bar
        surf += tint * exp(-abs(level - sv) * 60.0) * (0.8 + 1.5 * c.kick);
        // Neon running up the corners and along the ledges
        float corner = smoothstep(2.9, 2.98, min(abs(l.x), abs(l.y)));
        surf += tint * corner * (0.25 + 1.3 * sv + 1.0 * c.kick);
        float ledge = smoothstep(0.485, 0.5, abs(fract(v / 2.5) - 0.5));
        surf += tint * ledge * 0.07 * (0.5 + sv);
        // Beat sweeping down the avenue
        float pulse = exp(-abs(t - c.beatPhase * 60.0) * 0.25) * (1.0 - c.beatPhase) * step(0.5, c.bpm);
        surf += mix(tint, float3(1.0), 0.4) * pulse * (0.08 + 0.5 * win);
        // Sheen from the haze on the glass
        surf += haze * pow(1.0 - ndv, 3.0) * 1.5;
        col = mix(haze, surf, fog);
    }
    col += lights * 0.9;

    // Glow at the end of the avenue
    float2 vp = float2(dot(rd, rt), dot(rd, up)) / max(dot(rd, fw), 0.2);
    col += hazeLow * 0.05 * exp(-dot(vp, vp) * 5.0) * (0.5 + c.bass);
    return col;
}
