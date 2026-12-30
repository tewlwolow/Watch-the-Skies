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
float meteorVisibility = 0.0;
float meteorRate = 0.08;        // chance per slot per cycle
float meteorRadiantAz = 0.0;    // radians
float meteorRadiantEl = 0.8;    // radians

float meteorBrightness = 1.0;
float fireballChance = 0.03;

#define SLOTS 6

float hash11(float p)
{
    p = frac(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return frac(p);
}

float4 meteorPS(float2 tex : TEXCOORD0) : COLOR0
{
    float4 scene = tex2Dlod(s0, float4(tex, 0, 0));
    if(isInterior || isUnderwater || meteorVisibility <= 0.001)
        return scene;

    float depth = tex2Dlod(s1, float4(tex, 0, 0)).r;
    float3 dir = normalize(toWorld(tex));
    float sunZ = normalize(sunpos + float3(0, 0, 0.00001)).z;

    float mask = meteorVisibility *
        smoothstep(5000000.0, 10000000.0, depth) *
        smoothstep(0.03, 0.15, dir.z) *
        (1.0 - smoothstep(-0.17, 0.0, sunZ));

    [branch]
    if(mask <= 0.001)
        return scene;

    float pixel = 2.0 * rcpres.x / mproj[0][0];
    float3 radiant = float3(
        cos(meteorRadiantEl) * sin(meteorRadiantAz),
        cos(meteorRadiantEl) * cos(meteorRadiantAz),
        sin(meteorRadiantEl));
    float3 light = float3(0, 0, 0);

    [loop]
    for(int i = 0; i < SLOTS; i++)
    {
        float period = 4.5 + i * 0.83;
        float clock = time / period + i * 0.37;
        float id = fmod(floor(clock), 997.0) + i * 131.0;

        [branch]
        if(hash11(id + 0.5) < meteorRate)
        {
            float big = step(hash11(id + 7.1), fireballChance);
            float life = lerp(0.5, 1.1, hash11(id + 2.3)) * (1.0 + big * 1.5);
            float delay = hash11(id + 3.7) * max(period - life, 0.0);
            float age = (frac(clock) * period - delay) / life;

            [branch]
            if(age > 0.0 && age < 1.0)
            {
                float az = hash11(id + 11.9) * 6.2831853;
                float z = lerp(0.20, 0.95, hash11(id + 17.3));
                float3 start = float3(sqrt(1.0 - z * z) * float2(sin(az), cos(az)), z);

                // Meteors of one night fly away from the same point.
                float3 travel = normalize(start * dot(start, radiant) - radiant + 0.0001);
                float reach = lerp(0.10, 0.32, hash11(id + 23.1)) * (1.0 + big);

                float3 head = normalize(start + travel * reach * age);
                float3 back = normalize(start + travel * reach * max(age - 0.45, 0.0));
                float3 seg = head - back;
                float k = saturate(dot(dir - back, seg) / max(dot(seg, seg), 0.0000001));
                float dist = length(dir - back - seg * k);

                float width = pixel * (0.7 + big * 1.6) * (0.35 + 0.65 * k);
                float fade = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(0.6, 1.0, age));

                float streak = exp(-dist * dist / (width * width)) * k * k;
                float headDist = length(dir - head);
                float glow = exp(-headDist / (pixel * (3.0 + big * 14.0))) * (0.35 + big * 0.4);

                float3 tint = lerp(float3(0.75, 0.85, 1.0), float3(1.0, 0.82, 0.55),
                    step(0.7, hash11(id + 29.7)));
                tint = lerp(tint, float3(0.55, 1.0, 0.75), big);

                light += tint * (streak + glow) * fade *
                    lerp(0.45, 1.0, hash11(id + 31.3)) * (1.0 + big * 0.8);
            }
        }
    }

    scene.rgb += saturate(light * meteorBrightness) * mask * (1.0 - saturate(scene.rgb));
    return scene;
}

technique T0 < string MGEinterface = "MGE XE 0"; string category = "atmosphere"; >
{
    pass { PixelShader = compile ps_3_0 meteorPS(); }
}
