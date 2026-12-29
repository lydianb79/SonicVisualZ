// name: Living Caves
// A winding flight through organic caverns (a gyroid surface) whose walls thicken, thin and
// ripple from section to section. Veins of light in the rock carry the spectrum.

static float2 cavePath(float z) {
    return float2(sin(z * 0.11) * 2.4 + sin(z * 0.047) * 3.0, cos(z * 0.09) * 1.8 + sin(z * 0.031) * 2.0);
}

static float caveMap(float3 p, float thickness, float ripple) {
    float3 q = p * 0.55;
    float g = dot(sin(q), cos(q.yzx));
    float g2 = dot(sin(q * 2.3 + 1.0), cos(q.zxy * 2.3));
    float d = (abs(g + ripple * 0.3 * g2) - thickness) / 0.55 * 0.55;
    // Keep a clear tube around the flight path.
    float tube = 1.25 - length(p.xy - cavePath(p.z));
    // (blended smoothly so the opening looks eroded rather than drilled)
    float h = saturate(0.5 + 0.5 * (tube - d) / 0.6);
    return mix(d, tube, h) + 0.6 * h * (1.0 - h);
}

float3 render(Ctx c) {
    float z = c.flowTime * 3.0 + c.bassTime * 0.5;
    float3 ro = float3(cavePath(z), z);
    float3 target = float3(cavePath(z + 3.5), z + 3.5);
    float3 fw = normalize(target - ro);
    float3 rt = normalize(cross(float3(0, 1, 0), fw));
    float3 up = cross(fw, rt);
    // Lean into the bends, and look around a little
    float lean = (cavePath(z + 2.0).x - cavePath(z - 2.0).x) * 0.12;
    float2 sp = rot(lean + 0.2 * sin(c.time * 0.07)) * c.p;
    float3 rd = normalize(fw * (1.0 - 0.1 * c.kick) + rt * (sp.x + (vary(c, 5.0) - 0.5) * 0.5) + up * sp.y);

    float thickness = mix(0.06, 0.42, vary(c, 1.0)) + 0.05 * c.bass;
    float ripple = vary(c, 2.0) + 0.3 * c.mid;
    float hue = vary(c, 3.0);

    float t = 0.05;
    float glow = 0.0;
    bool hit = false;
    for (int i = 0; i < 90; i++) {
        float d = caveMap(ro + rd * t, thickness, ripple);
        glow += exp(-d * 3.0) * max(d, 0.03);
        if (d < 0.002 + t * 0.0015) { hit = true; break; }
        t += max(d, 0.015);
        if (t > 60.0) break;
    }

    float fog = exp(-t * 0.055);
    float3 ambient = spectral(hue + 0.55);
    float3 col = float3(0.0);
    if (hit) {
        float3 pos = ro + rd * t;
        float2 e = float2(0.005, -0.005);
        float3 n = normalize(e.xyy * caveMap(pos + e.xyy, thickness, ripple) + e.yyx * caveMap(pos + e.yyx, thickness, ripple) +
                             e.yxy * caveMap(pos + e.yxy, thickness, ripple) + e.xxx * caveMap(pos + e.xxx, thickness, ripple));
        float ndv = saturate(dot(n, -rd));
        float ao = saturate(caveMap(pos + n * 0.5, thickness, ripple) / 0.5);

        float pattern = dot(sin(pos * 1.4), cos(pos.zxy * 1.4));
        float veins = pow(saturate(1.0 - abs(sin(pattern * 3.0 + c.flowTime * 0.8))), 22.0);
        float cells = pow(saturate(1.0 - abs(sin(pattern * 9.0 - c.flowTime * 0.5))), 4.0);
        float sv = spectrum(c, 0.04 + 0.75 * fract(pos.z * 0.035 + pattern * 0.12));
        float3 tint = spectral(hue + pos.z * 0.012 + pattern * 0.16);
        tint = mix(tint, tint * tint, 0.4);
        float pulse = exp(-abs(t - c.beatPhase * 40.0) * 0.35) * (1.0 - c.beatPhase) * step(0.5, c.bpm);

        float3 surf = tint * 0.06 * (0.15 + 0.85 * ndv * ndv) * (0.2 + 0.8 * ao);
        surf += tint * veins * (0.3 + 2.4 * sv * sv + 1.5 * pulse);
        surf += tint.yzx * cells * 0.035 * (0.3 + sv + 2.0 * c.snap);
        surf += tint.zxy * (1.0 - ao) * 0.14 * (0.5 + c.bass);
        // Wet sheen from the light we carry
        surf += mix(tint, float3(1.0), 0.5) * pow(ndv, 12.0) * 0.14 / (1.0 + t * 0.15);
        surf += mix(tint, float3(1.0), 0.4) * pow(1.0 - ndv, 3.0) * (0.12 + 0.4 * c.kick + 0.5 * pulse);
        col = surf * fog;
    }
    col += ambient * glow * 0.002 * (0.4 + c.level) + ambient * (1.0 - fog) * 0.02;
    return col;
}
