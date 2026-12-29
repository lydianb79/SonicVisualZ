// name: Skyline
// A city of light: a true 3D spectrum analyser. Each row of towers is one moment of music,
// the newest at the front; bass stands in the middle and the highs out at the edges.

static float towerHeight(Ctx c, float2 cell) {
    if (abs(cell.x + 0.5) > 16.0 || cell.y < -16.0 || cell.y >= 16.0) return 0.0;
    float fx = abs(cell.x + 0.5) / 16.0;
    float age = (cell.y + 16.5) / 32.0;
    float h = history(c, 0.01 + fx * 0.82, age * 0.9);
    return 0.12 + 7.0 * h * h * (1.0 - 0.35 * age);
}

float3 render(Ctx c) {
    // Each section picks its own vantage point: low and close, or high and wide.
    float orbit = 0.4 * sin(c.time * 0.1) + (vary(c, 1.0) - 0.5) * 1.7;
    float camR = mix(19.0, 31.0, vary(c, 2.0));
    float hueOff = vary(c, 4.0) * 0.7;
    float3 ro = float3(sin(orbit) * camR, mix(4.5, 13.0, vary(c, 3.0)) + 1.0 * sin(c.time * 0.13), -cos(orbit) * camR);
    float3 ta = float3(0.0, 1.8, -3.0);
    float3 fw = normalize(ta - ro);
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    float3 rd = normalize(fw * 1.7 + rt * c.p.x + up * c.p.y);

    // Sky
    float3 skyTop = float3(0.01, 0.0, 0.04);
    float3 skyLow = mix(float3(0.5, 0.08, 0.4), float3(0.1, 0.25, 0.6), 0.5 + 0.5 * sin(c.time * 0.06));
    float3 sky = mix(skyLow * (0.08 + 0.12 * c.level), skyTop, pow(saturate(rd.y * 3.0 + 0.1), 0.5));
    float3 col = sky;

    if (rd.y < -0.001) {
        float tFloor = -ro.y / rd.y;
        float t = max(0.0, (ro.y - 7.4) / -rd.y);
        bool hit = false;
        float3 pos = ro;
        float h = 0.0;
        float2 cell = float2(0.0);
        float2 inv = 1.0 / max(abs(rd.xz), float2(1e-4));
        for (int i = 0; i < 110; i++) {
            pos = ro + rd * t;
            cell = floor(pos.xz);
            h = towerHeight(c, cell);
            float2 local = pos.xz - cell - 0.5;
            float2 q = abs(local) - 0.36;
            float side = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
            float d = max(side, pos.y - h);
            if (d < 0.004) { hit = true; break; }
            // Never step past the edge of the current cell, so no tower is skipped.
            float2 f = fract(pos.xz);
            float2 toEdge = float2(rd.x > 0.0 ? 1.0 - f.x : f.x, rd.z > 0.0 ? 1.0 - f.y : f.y) * inv;
            t += min(max(d, 0.004), min(toEdge.x, toEdge.y) + 0.004);
            if (t > tFloor) break;
        }

        float fogDistance = hit ? t : tFloor;
        float3 surf;
        if (hit) {
            float fx = abs(cell.x + 0.5) / 16.0;
            float hn = saturate(h / 5.0);
            float3 tint = spectral(0.82 + hueOff - fx * 0.55 + c.time * 0.015);
            float3 hot = mix(tint, float3(1.0, 0.9, 0.7), smoothstep(0.7, 1.3, h / 5.0));
            float top = smoothstep(h - 0.06, h - 0.01, pos.y);
            float2 local = abs(pos.xz - cell - 0.5);
            float edge = smoothstep(0.3, 0.36, max(local.x, local.y));
            float storeys = smoothstep(0.35, 0.5, abs(fract(pos.y * 2.5) - 0.5) * 2.0);
            float grad = pow(saturate(pos.y / max(h, 0.2)), 1.6);
            surf = tint * (0.015 + 0.3 * hn * grad * (0.3 + 0.7 * storeys));
            surf += hot * top * (0.035 + 2.2 * hn * hn);
            surf += hot * edge * (1.0 - top) * (0.04 + 0.5 * hn) * grad;
            // Front row flashes on the kick
            surf *= 1.0 + 1.5 * c.kick * exp(-(cell.y + 16.0) * 0.4);
        } else {
            // Polished ground: grid lines and a soft glow from the towers standing on it
            float3 fp = ro + rd * tFloor;
            float2 g = abs(fract(fp.xz) - 0.5);
            float line = smoothstep(0.47, 0.5, max(g.x, g.y));
            float inside = step(abs(fp.x), 16.0) * step(abs(fp.z), 16.0);
            float glow = towerHeight(c, floor(fp.xz));
            surf = float3(0.01, 0.0, 0.025);
            surf += spectral(0.82 + hueOff - abs(fp.x) / 16.0 * 0.55 + c.time * 0.015) * (line * 0.05 + inside * 0.01 * glow);
            // Beat ripple across the ground
            float ring = length(fp.xz - float2(0.0, -16.0)) - 40.0 * c.beatPhase;
            surf += float3(0.5, 0.6, 1.0) * exp(-abs(ring) * 1.2) * (1.0 - c.beatPhase) * 0.25 * step(0.5, c.bpm);
        }
        col = mix(sky, surf, exp(-fogDistance * 0.018));
    }

    // Horizon glow
    col += skyLow * 0.004 / (abs(rd.y + 0.02) + 0.03) * (0.5 + c.bass);
    return col;
}
