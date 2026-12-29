// name: Neon Lattice
// Flying through an endless scaffold of light. Every few seconds the flight banks through a
// 90-degree turn into a new corridor - sideways, up or down - and each stretch has its own
// tube thickness and palette. Tubes glow with the spectrum; beats send a shell of light ahead.

// The lattice repeats every 4 units, with tubes on the cell edges and open corridors between.
static float latticeBeams(float3 p) {
    float3 q = abs(fract(p / 4.0 + 0.5) - 0.5) * 4.0;
    float3 r = 2.0 - q;
    return min(length(r.yz), min(length(r.xz), length(r.xy)));
}

static float latticeNodes(float3 p) {
    float3 q = abs(fract(p / 4.0 + 0.5) - 0.5) * 4.0;
    return length(2.0 - q);
}

static float latticeMap(float3 p, float thickness, float nodeSize) {
    return min(latticeBeams(p) - thickness, latticeNodes(p) - nodeSize);
}

// Flight path: straight legs of LEG units, each along a different axis than the last, joined
// by rounded corners. LEG is a multiple of the lattice period, so every leg starts from an
// equivalent spot and the camera always stays in the middle of a corridor.
constant float LEG = 24.0;
constant float TURN = 7.0;

static float3 legAxis(float k) {
    float a = gmod(k, 3.0);
    float sgn = hash11(k * 7.31 + 1.7) > 0.5 ? 1.0 : -1.0;
    return a < 0.5 ? float3(sgn, 0, 0) : (a < 1.5 ? float3(0, sgn, 0) : float3(0, 0, sgn));
}

// Position at a travelled distance, expressed in the coordinates of leg `kRef`.
static float3 flightPath(float dist, float kRef) {
    float k = floor(dist / LEG);
    float s = dist - k * LEG;
    float sp = max(s - (LEG - TURN), 0.0);
    float along = TURN * 0.5 + min(s, LEG - TURN) + sp - sp * sp / (2.0 * TURN);
    float next = sp * sp / (2.0 * TURN);
    float3 p = legAxis(k) * along + legAxis(k + 1.0) * next;
    if (k > kRef) p += legAxis(kRef) * LEG;
    return p;
}

float3 render(Ctx c) {
    float dist = c.flowTime * 3.4 + c.bassTime * 0.6;
    float k = floor(dist / LEG);
    float s = dist - k * LEG;

    float3 ro = flightPath(dist, k);
    float3 fw = normalize(flightPath(dist + 3.5, k) - ro);       // look into the turn early

    // Bank through each turn: "up" swings from one free axis to the next.
    float turn = smoothstep(0.0, 1.0, saturate((s - (LEG - TURN - 2.0)) / (TURN + 2.0)));
    float3 upRef = normalize(mix(abs(legAxis(k + 2.0)), abs(legAxis(k + 3.0)), turn));
    float3 rt = normalize(cross(upRef, fw));
    float3 up = cross(fw, rt);

    ro += 0.45 * (rt * sin(c.time * 0.21) + up * cos(c.time * 0.17));
    float2 sp = rot(0.3 * sin(c.time * 0.09)) * c.p;
    float3 rd = normalize(fw * (1.15 - 0.12 * c.kick) + rt * sp.x + up * sp.y);

    // Each leg has its own look, blended through the turn.
    float thickness = mix(0.06 + 0.1 * hash11(k + 0.5), 0.06 + 0.1 * hash11(k + 1.5), turn);
    float nodeSize = 0.28 + 0.2 * c.bass + 0.1 * c.kick;
    float hueShift = mix(hash11(k * 3.1), hash11((k + 1.0) * 3.1), turn);
    float hueSpread = mix(0.12 + 0.45 * hash11(k * 5.7), 0.12 + 0.45 * hash11((k + 1.0) * 5.7), turn);

    float3 col = float3(0.0);
    float t = 0.1;
    float pulseT = c.beatPhase * 46.0;
    float pulseOn = (1.0 - c.beatPhase) * step(0.5, c.bpm);

    for (int i = 0; i < 72; i++) {
        float3 pos = ro + rd * t;
        float beams = latticeBeams(pos);
        float nodes = latticeNodes(pos);
        float d = min(beams - thickness, nodes - nodeSize);

        // Which lattice cell we are in picks the colour and the slice of spectrum. The pattern
        // repeats every six cells, so it lines up again after each leg.
        float3 id = floor(pos / 4.0);
        float f = fract((id.x + 2.0 * id.y + 3.0 * id.z) / 6.0);
        float sv = spectrum(c, 0.04 + f * 0.75);
        float3 tint = spectral(hueShift + f * hueSpread + c.time * 0.02);
        tint = mix(tint, tint * tint, 0.5);
        float fog = exp(-t * 0.05);

        float stepLength = max(d * 0.85, 0.04);
        float beamGlow = exp(-max(beams - thickness, 0.0) * 7.0);
        float nodeGlow = exp(-max(nodes - nodeSize, 0.0) * 3.5);
        float pulse = exp(-abs(t - pulseT) * 0.35) * pulseOn;
        col += tint * beamGlow * (0.006 + 0.12 * sv * sv + 0.35 * pulse) * fog * stepLength;
        col += mix(tint, float3(1.0), 0.4) * nodeGlow * (0.004 + 0.1 * c.kick + 0.2 * sv * pulse) * fog * stepLength;

        if (d < 0.002) {
            // Packets of energy running along the tubes
            float run = pow(0.5 + 0.5 * sin((pos.x + pos.y + pos.z) * 4.7124 - c.flowTime * 7.0), 6.0);
            float lit = 0.05 + (0.12 + 0.88 * run) * (0.45 + 2.4 * sv * sv + 2.0 * pulse);
            float2 e = float2(0.01, -0.01);
            float3 n = normalize(e.xyy * latticeMap(pos + e.xyy, thickness, nodeSize) + e.yyx * latticeMap(pos + e.yyx, thickness, nodeSize) +
                                 e.yxy * latticeMap(pos + e.yxy, thickness, nodeSize) + e.xxx * latticeMap(pos + e.xxx, thickness, nodeSize));
            float ndv = saturate(dot(n, -rd));
            col += tint * lit * (0.35 + 0.65 * ndv) * fog;
            col += mix(tint, float3(1.0), 0.5) * pow(1.0 - ndv, 2.5) * (0.35 + 0.9 * sv + 1.0 * pulse + 1.5 * c.snap) * fog;
            break;
        }
        t += stepLength;
        if (t > 70.0) break;
    }

    float r = length(c.p);
    col += spectral(hueShift + 0.4) * 0.005 / (r * r + 0.08) * (0.4 + c.level);
    return col;
}
