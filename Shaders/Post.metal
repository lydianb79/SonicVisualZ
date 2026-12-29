// Bloom and final composite.
struct PostUniforms {
    float4 a;
    float4 b;
};

// a.xy = source texel size, a.z = 1 for the first (thresholded) level, a.w = threshold
fragment float4 bloom_down_fs(VSOut in [[stage_in]],
                              constant PostUniforms &u [[buffer(0)]],
                              texture2d<float> src [[texture(0)]],
                              sampler samp [[sampler(0)]]) {
    float2 h = u.a.xy;
    float3 col = src.sample(samp, in.uv).rgb * 4.0;
    col += src.sample(samp, in.uv + float2(-h.x, -h.y)).rgb;
    col += src.sample(samp, in.uv + float2( h.x, -h.y)).rgb;
    col += src.sample(samp, in.uv + float2(-h.x,  h.y)).rgb;
    col += src.sample(samp, in.uv + float2( h.x,  h.y)).rgb;
    col *= 0.125;
    if (u.a.z > 0.5) {
        col = min(col, 24.0);
        float br = max(col.r, max(col.g, col.b));
        float knee = u.a.w * 0.6;
        float soft = clamp(br - u.a.w + knee, 0.0, 2.0 * knee);
        soft = soft * soft / (4.0 * knee + 1e-4);
        col *= max(soft, br - u.a.w) / max(br, 1e-4);
    }
    return float4(col, 1.0);
}

// a.xy = source texel size. Blended additively onto the next larger level.
fragment float4 bloom_up_fs(VSOut in [[stage_in]],
                            constant PostUniforms &u [[buffer(0)]],
                            texture2d<float> src [[texture(0)]],
                            sampler samp [[sampler(0)]]) {
    float2 h = u.a.xy;
    float3 col = src.sample(samp, in.uv + float2(-2.0 * h.x, 0.0)).rgb;
    col += src.sample(samp, in.uv + float2( 2.0 * h.x, 0.0)).rgb;
    col += src.sample(samp, in.uv + float2(0.0, -2.0 * h.y)).rgb;
    col += src.sample(samp, in.uv + float2(0.0,  2.0 * h.y)).rgb;
    col += src.sample(samp, in.uv + float2(-h.x,  h.y)).rgb * 2.0;
    col += src.sample(samp, in.uv + float2( h.x,  h.y)).rgb * 2.0;
    col += src.sample(samp, in.uv + float2(-h.x, -h.y)).rgb * 2.0;
    col += src.sample(samp, in.uv + float2( h.x, -h.y)).rgb * 2.0;
    return float4(col / 12.0, 1.0);
}

// a = (chromatic aberration, bloom intensity, exposure, time), b = (vignette, grain, -, -)
fragment float4 composite_fs(VSOut in [[stage_in]],
                             constant PostUniforms &u [[buffer(0)]],
                             texture2d<float> scene [[texture(0)]],
                             texture2d<float> bloom [[texture(1)]],
                             sampler samp [[sampler(0)]]) {
    float2 uv = in.uv;
    float2 d = uv - 0.5;
    float ca = u.a.x * (0.3 + dot(d, d) * 4.0);
    float3 col;
    col.r = scene.sample(samp, uv - d * ca).r;
    col.g = scene.sample(samp, uv).g;
    col.b = scene.sample(samp, uv + d * ca).b;

    col += bloom.sample(samp, uv).rgb * u.a.y;
    col *= u.a.z;

    // Filmic tone mapping (ACES approximation)
    col = (col * (2.51 * col + 0.03)) / (col * (2.43 * col + 0.59) + 0.14);
    col = saturate(col);

    col *= 1.0 - u.b.x * dot(d, d) * 1.6;
    col = pow(col, float3(1.0 / 2.2));

    float grain = hash21(uv * float2(1920.0, 1080.0) + fract(u.a.w) * 311.7) - 0.5;
    col += grain * u.b.y;
    return float4(saturate(col), 1.0);
}
