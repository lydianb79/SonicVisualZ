// name: Chrome Pulse
// Liquid metal, ray-marched: a core that swells with the bass and five satellites, each sized
// by its own band, melting in and out of it. Everything mirrors a neon studio.

static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

static float3 envColor(Ctx c, float3 d, float sharp) {
    // Dark studio with a gradient backdrop
    float3 col = mix(float3(0.02, 0.01, 0.06), float3(0.12, 0.02, 0.16), saturate(d.y * 0.5 + 0.5));
    col += neon(d.y * 0.3 + c.time * 0.03 + c.beatCount * 0.04) * 0.05;
    // Overhead soft box
    col += float3(1.0, 0.92, 0.85) * smoothstep(0.55, 0.95, d.y) * 2.2;
    // Two tall strip lights that sweep around
    float az = atan2(d.z, d.x);
    float stripA = pow(saturate(cos(az - c.time * 0.2)), sharp) * smoothstep(0.9, 0.2, abs(d.y));
    float stripB = pow(saturate(cos(az + 2.3 + c.time * 0.13)), sharp) * smoothstep(0.9, 0.2, abs(d.y));
    col += float3(1.0, 0.2, 0.7) * stripA * (1.2 + 4.0 * c.mid);
    col += float3(0.15, 0.75, 1.0) * stripB * (1.2 + 4.0 * c.treble);
    // Horizon line and a glowing floor
    col += float3(0.6, 0.3, 1.0) * exp(-abs(d.y + 0.15) * 30.0) * (0.6 + 1.5 * c.kick);
    col += float3(0.25, 0.05, 0.35) * smoothstep(-0.2, -1.0, d.y) * 0.6;
    return col;
}

static float mapBlob(Ctx c, float3 p, float4 ra, float rb) {
    float t = c.flowTime;
    float d = length(p) - (0.72 + 0.1 * c.bass + 0.07 * c.kick);
    d += (0.05 + 0.2 * c.bass) * sin(p.x * 2.6 + t * 1.3) * sin(p.y * 2.9 + t * 1.1) * sin(p.z * 2.4 - t * 0.9);
    d += 0.035 * c.mid * sin(p.x * 6.0 - t * 2.0) * sin(p.y * 5.5 + t * 1.7) * sin(p.z * 6.3 + t * 1.4);
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float ang = t * (0.5 + 0.11 * fi) + fi * 1.2566;
        float orbit = 1.2 + 0.25 * sin(t * 0.4 + fi * 1.9);
        float3 pos = float3(cos(ang) * orbit, 0.55 * sin(ang * 1.3 + fi * 2.0), sin(ang) * orbit);
        float rad = i < 4 ? ra[i] : rb;
        d = smin(d, length(p - pos) - rad, 0.5);
    }
    return d * 0.7;
}

float3 render(Ctx c) {
    float camA = c.time * 0.13 + c.bassTime * 0.04;
    float camR = mix(3.0, 4.8, vary(c, 1.0));
    float3 ro = float3(sin(camA) * camR, 0.6 * sin(c.time * 0.21) + (vary(c, 2.0) - 0.5) * 3.2, cos(camA) * camR);
    float3 fw = normalize(-ro);
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    float3 rd = normalize(fw * 1.7 + rt * c.p.x + up * c.p.y);

    // Satellite sizes: one band each, from bass to treble
    float4 ra = 0.14 + 0.24 * float4(spectrum(c, 0.06), spectrum(c, 0.2), spectrum(c, 0.36), spectrum(c, 0.52));
    float rb = 0.14 + 0.24 * spectrum(c, 0.7);

    // The studio itself stays dim so the metal carries the picture.
    float3 col = envColor(c, rd, 260.0) * 0.3 * (1.0 - 0.25 * length(c.p));

    float b = dot(ro, rd);
    float disc = b * b - (dot(ro, ro) - 2.3 * 2.3);
    float glowAcc = 0.0;
    if (disc > 0.0) {
        float t = max(0.0, -b - sqrt(disc));
        float tMax = -b + sqrt(disc);
        bool hit = false;
        for (int i = 0; i < 80; i++) {
            float d = mapBlob(c, ro + rd * t, ra, rb);
            glowAcc += 0.004 / (1.0 + d * d * 300.0);
            if (d < 0.0015) { hit = true; break; }
            t += d;
            if (t > tMax) break;
        }
        if (hit) {
            float3 pos = ro + rd * t;
            float2 e = float2(0.004, -0.004);
            float3 n = normalize(e.xyy * mapBlob(c, pos + e.xyy, ra, rb) + e.yyx * mapBlob(c, pos + e.yyx, ra, rb) +
                                 e.yxy * mapBlob(c, pos + e.yxy, ra, rb) + e.xxx * mapBlob(c, pos + e.xxx, ra, rb));
            float ndv = saturate(dot(n, -rd));
            float fres = pow(1.0 - ndv, 4.0);
            float3 film = spectral(ndv * 1.1 + c.time * 0.05 + dot(n, float3(0.3, 0.5, 0.2)));
            float3 refl = envColor(c, reflect(rd, n), 18.0);
            col = refl * mix(float3(0.95), film * 1.3, 0.35);
            col += film * fres * (0.35 + 1.0 * c.kick);
            col *= 0.6 + 0.4 * ndv;
        }
    }
    col += float3(0.5, 0.3, 1.0) * glowAcc * (0.3 + c.bass);
    return hueShift(col, (vary(c, 3.0) - 0.5) * 3.0);
}
