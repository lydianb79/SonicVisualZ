// Appended after each preset: builds the context, calls render(), and dissolves
// from the previous preset's last image while a transition is running.
fragment float4 scene_fs(VSOut in [[stage_in]],
                         constant Uniforms &u [[buffer(0)]],
                         texture2d<float> spectrumTex [[texture(0)]],
                         texture2d<float> waveTex [[texture(1)]],
                         texture2d<float> histTex [[texture(2)]],
                         texture2d<float> prevTex [[texture(3)]],
                         sampler samp [[sampler(0)]]) {
    Ctx c;
    c.uv = in.uv;
    c.res = u.res.xy;
    c.aspect = u.res.x / u.res.y;
    c.p = float2((in.uv.x - 0.5) * 2.0 * c.aspect, (0.5 - in.uv.y) * 2.0);
    c.time = u.res.z;
    c.dt = u.res.w;
    c.bass = u.bands.x;
    c.mid = u.bands.y;
    c.treble = u.bands.z;
    c.level = u.bands.w;
    c.beat = u.beat.x;
    c.beatCount = u.beat.y;
    c.histPhase = u.beat.w;
    c.beatPhase = u.extra.x;
    c.kick = u.extra.y;
    c.snap = u.extra.z;
    c.bpm = u.extra.w;
    c.section = u.variation.x;
    c.sectionBlend = u.variation.y;
    c.bassTime = u.times.x;
    c.midTime = u.times.y;
    c.trebleTime = u.times.z;
    c.flowTime = u.times.w;
    c.spectrumTex = spectrumTex;
    c.waveTex = waveTex;
    c.histTex = histTex;
    c.prevTex = prevTex;
    c.samp = samp;

    float3 col = render(c);

    float t = u.beat.z;
    if (t < 1.0) {
        float2 q = (in.uv - 0.5) * 0.975 + 0.5;
        float3 old = prevTex.sample(samp, q).rgb * 0.97;
        float k = smoothstep(0.0, 1.0, t);
        col = mix(old, col, k * k);
    }

    col = clamp(col, 0.0, 48.0);
    return float4(col, 1.0);
}
