int mgeflags = 9;

float3 eyepos, sunpos;
float4x4 mview, mproj;
float2 rcpres;
float time;
bool isInterior, isUnderwater;

texture lastshader;
texture depthframe;
sampler s0 = sampler_state { texture = <lastshader>; addressu = clamp; addressv = clamp; magfilter = linear; minfilter = linear; };
sampler s1 = sampler_state { texture = <depthframe>; addressu = clamp; addressv = clamp; magfilter = point; minfilter = point; };

float3 toWorld(float2 tex)
{
    float3 v = float3(mview[0][2], mview[1][2], mview[2][2]);
    v += (2.0 * tex.x - 1.0) / mproj[0][0] * float3(mview[0][0], mview[1][0], mview[2][0]);
    v -= (2.0 * tex.y - 1.0) / mproj[1][1] * float3(mview[0][1], mview[1][1], mview[2][1]);
    return v;
}

// Set from Lua.
float dustAmount = 0.0;

float dustBrightness = 0.9;
float dustFallSpeed = 4.0;      // units per second
float sunPillarStrength = 0.35;

#define LAYERS 7
#define DENSITY 0.55            // share of crystals kept, 0 to 1

float3 hash33(float3 p)
{
    p = frac(p * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return frac((p.xxy + p.yxx) * p.zyx);
}

float4 dustPS(float2 tex : TEXCOORD0) : COLOR0
{
    float4 scene = tex2Dlod(s0, float4(tex, 0, 0));
    if(isInterior || isUnderwater || dustAmount <= 0.001)
        return scene;

    float depth = tex2Dlod(s1, float4(tex, 0, 0)).r;
    float3 forward = float3(mview[0][2], mview[1][2], mview[2][2]);
    float3 dir = normalize(toWorld(tex));
    float viewScale = dot(dir, forward);
    float pixel = 2.0 * rcpres.x / mproj[0][0];
    float3 sunDir = normalize(sunpos + float3(0, 0, 0.00001));
    float day = smoothstep(-0.10, 0.15, sunDir.z);
    float3 drift = float3(2.0, 1.0, -dustFallSpeed) * time;

    float3 light = float3(0, 0, 0);
    float reach = 110.0;

    [loop]
    for(int i = 0; i < LAYERS; i++)
    {
        float size = reach * 0.10;
        float3 q = eyepos + dir * reach - drift;
        float3 cell = floor(q / size);
        float3 wrapped = cell - 289.0 * floor(cell / 289.0) + i * 19.0;
        float3 r = hash33(wrapped);
        float3 r2 = hash33(wrapped + 47.0);

        float3 rel = (cell + 0.25 + 0.5 * r) * size + drift - eyepos;
        float along = dot(rel, dir);
        float miss = length(rel - dir * along) / max(along, 1.0);

        float radius = pixel * (1.0 + 1.3 * r2.x);
        float dot_ = saturate(1.0 - miss / radius);
        float near_ = saturate(1.5 - abs(along - reach) / (size * 0.6));
        float shown = step(along * viewScale, depth) *
            step(frac(r2.x * 7.31 + r2.z * 3.17), DENSITY);

        // Each crystal flashes briefly as it turns.
        float flash = pow(0.5 + 0.5 * sin(time * (1.5 + 3.0 * r2.y) + r2.z * 6.283), 10.0);

        // Mostly icy white, with the odd faint prismatic glint.
        float3 prism = saturate(0.6 + 0.6 * cos(6.283 * (r.x + float3(0.0, 0.33, 0.67))));
        float3 ice = float3(0.90, 0.94, 1.0);
        float3 tint = lerp(ice, lerp(ice, prism, 0.3), step(0.96, r.y));

        light += tint * dot_ * near_ * shown * (0.08 + flash) * lerp(1.0, 0.55, i / 6.0);
        reach *= 1.45;
    }

    // Sparkle harder when looking towards a low sun.
    float toSun = pow(saturate(dot(dir, sunDir)), 6.0);
    light *= dustBrightness * lerp(0.55, 1.0, day) * (1.0 + toSun * day);

    // Sun pillar: a soft vertical column at sunrise and sunset.
    float low = smoothstep(-0.07, 0.0, sunDir.z) * (1.0 - smoothstep(0.10, 0.28, sunDir.z));
    float2 flatDir = normalize(dir.xy + 0.00001);
    float2 flatSun = normalize(sunDir.xy + 0.00001);
    float side = 1.0 - dot(flatDir, flatSun);
    float column = exp(-side / 0.00035) *
        exp(-abs(dir.z - sunDir.z) / 0.14) *
        smoothstep(5000000.0, 10000000.0, depth);
    light += float3(1.0, 0.68, 0.40) * column * low * sunPillarStrength;

    scene.rgb += saturate(light * dustAmount) * (1.0 - saturate(scene.rgb));
    return scene;
}

technique T0 < string MGEinterface = "MGE XE 0"; string category = "atmosphere"; >
{
    pass { PixelShader = compile ps_3_0 dustPS(); }
}
