
int mgeflags = 9;

float3 eyepos, sunpos;
float4x4 mview, mproj;
float2 rcpres;
float time;
bool isInterior, isUnderwater;

texture lastshader;
texture depthframe;

sampler s0 = sampler_state
{
    texture = <lastshader>;
    addressu = clamp;
    addressv = clamp;
    magfilter = linear;
    minfilter = linear;
};

sampler s1 = sampler_state
{
    texture = <depthframe>;
    addressu = clamp;
    addressv = clamp;
    magfilter = point;
    minfilter = point;
};

// Set from Lua.
float meteorVisibility = 0.0;
float meteorRate = 0.08;
float meteorRadiantAz = 0.0;
float meteorRadiantEl = 0.8;

float meteorBrightness = 1.0;
float fireballChance = 0.03;
float meteorMagic = 0.08;

#define SLOTS 6

float hash11(float p)
{
    p = frac(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return frac(p);
}

float3 toWorld(float2 tex)
{
    float3 v = float3(
        mview[0][2],
        mview[1][2],
        mview[2][2]
    );

    v += (2.0 * tex.x - 1.0) / mproj[0][0] *
        float3(mview[0][0], mview[1][0], mview[2][0]);

    v -= (2.0 * tex.y - 1.0) / mproj[1][1] *
        float3(mview[0][1], mview[1][1], mview[2][1]);

    return v;
}

// Soft meteor streak.
float streakAt(
    float3 dir,
    float3 back,
    float3 head,
    float width,
    out float k)
{
    float3 seg = head - back;

    k = saturate(
        dot(dir - back, seg) /
        max(dot(seg, seg), 0.0000001)
    );

    float dist = length(dir - back - seg * k);

    float w = width * (0.2 + 0.8 * k);

    return exp(-dist * dist / (w * w)) *
        k * sqrt(k);
}

// Soft individual glitter particle.
float glitterAt(
    float3 dir,
    float3 pos,
    float radius,
    float strength)
{
    float d = length(dir - pos);

    float core = exp(
        -d * d / (radius * radius)
    );

    float halo = exp(
        -d * d / (radius * radius * 9.0)
    );

    return strength * (core * 0.8 + halo * 0.2);
}

float4 meteorPS(float2 tex : TEXCOORD0) : COLOR0
{
    float4 scene = tex2Dlod(
        s0,
        float4(tex, 0, 0)
    );

    if(isInterior || isUnderwater || meteorVisibility <= 0.001)
        return scene;

    float depth = tex2Dlod(
        s1,
        float4(tex, 0, 0)
    ).r;

    float3 dir = normalize(toWorld(tex));

    float sunZ = normalize(
        sunpos + float3(0, 0, 0.00001)
    ).z;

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
        sin(meteorRadiantEl)
    );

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
            // Magical meteor types.
            // 1 = Azura's star.
            // 2 = Shattering shard.

            float magic = step(
                hash11(id + 41.3),
                meteorMagic
            ) * (
                1.0 + step(0.5, hash11(id + 43.9))
            );

            float azura = step(0.5, magic) *
                step(magic, 1.5);

            float shard = step(1.5, magic);

            float big = max(
                step(hash11(id + 7.1), fireballChance),
                azura
            );

            // Occasional slow-burning meteors.
            float slowBurn = step(
                0.78,
                hash11(id + 53.7)
            );

            float normalLife = lerp(
                0.8,
                1.6,
                hash11(id + 2.3)
            ) * (1.0 + big * 1.5);

            float slowLife = lerp(
                3.0,
                5.0,
                hash11(id + 57.1)
            ) * (1.0 + big * 0.5);

            float life = lerp(
                normalLife,
                slowLife,
                slowBurn
            );

            float delay = hash11(id + 3.7) *
                max(period - life, 0.0);

            float age = (
                frac(clock) * period - delay
            ) / life;

            [branch]
            if(age > 0.0 && age < 1.0)
            {
                float az = hash11(id + 11.9) *
                    6.2831853;

                float z = lerp(
                    0.20,
                    0.95,
                    hash11(id + 17.3)
                );

                float3 start = float3(
                    sqrt(1.0 - z * z) *
                    float2(sin(az), cos(az)),
                    z
                );

                // Shared radiant.
                float3 travel = normalize(
                    start * dot(start, radiant) -
                    radiant + 0.0001
                );

                // Longer trajectories for slow burners.
                float reach = lerp(
                    0.18,
                    0.50,
                    hash11(id + 23.1)
                ) * (1.0 + big * 0.6) *
                    (1.0 + slowBurn * 0.35);

                // Extended atmospheric tail.
                float tailLength = lerp(
                    0.85,
                    0.96,
                    slowBurn
                );

                float3 head = normalize(
                    start + travel * reach * age
                );

                float3 back = normalize(
                    start + travel * reach *
                    max(age - tailLength, 0.0)
                );

                float3 side = normalize(
                    cross(head, travel)
                );

                float width = pixel *
                    (0.9 + big * 1.9);

                // Gradual beginning and end.
                float fadeIn = smoothstep(
                    0.0,
                    0.08,
                    age
                );

                float fadeOut = 1.0 - smoothstep(
                    0.82,
                    1.0,
                    age
                );

                float fade = fadeIn * fadeOut;

                // Slow burners fade more gently.
                fade = lerp(
                    fade,
                    smoothstep(0.0, 0.12, age) *
                    (1.0 - smoothstep(0.88, 1.0, age)),
                    slowBurn
                );

                // Subtle natural flickering.
                float variation = hash11(id + 31.3);

                float flicker = 0.95 + 0.05 *
                    sin(
                        time * (4.0 + variation * 3.0) +
                        id * 2.7
                    );

                // Base meteor colour.
                float3 tint = lerp(
                    float3(0.78, 0.86, 1.0),
                    float3(1.0, 0.82, 0.60),
                    step(0.7, hash11(id + 29.7))
                );

                tint = lerp(
                    tint,
                    float3(0.55, 1.0, 0.75),
                    big
                );

                tint = lerp(
                    tint,
                    float3(0.72, 0.52, 1.0),
                    azura
                );

                tint = lerp(
                    tint,
                    float3(0.58, 0.72, 1.0),
                    shard
                );

                // Main streak.
                float k;

                float streak = streakAt(
                    dir,
                    back,
                    head,
                    width,
                    k
                );

                // =====================================
                // UNIVERSAL TAIL COLOUR GRADIENT
                // =====================================

                // Every meteor transitions from a
                // darker tail into a bright hot head.

                float3 tailColor = lerp(
                    tint,
                    float3(0.18, 0.22, 0.34),
                    0.55
                );

                float3 headColor = lerp(
                    tint,
                    float3(1.0, 0.95, 0.86),
                    0.65
                );

                // Special colour treatments.
                tailColor = lerp(
                    tailColor,
                    float3(0.25, 0.13, 0.55),
                    azura
                );

                headColor = lerp(
                    headColor,
                    float3(0.95, 0.85, 1.0),
                    azura
                );

                tailColor = lerp(
                    tailColor,
                    float3(0.22, 0.34, 0.65),
                    shard
                );

                headColor = lerp(
                    headColor,
                    float3(0.85, 0.95, 1.0),
                    shard
                );

                tailColor = lerp(
                    tailColor,
                    float3(0.40, 0.20, 0.15),
                    big * (1.0 - azura)
                );

                headColor = lerp(
                    headColor,
                    float3(1.0, 0.88, 0.65),
                    big * (1.0 - azura)
                );

                // Smooth colour transition along the trail.
                float gradient = smoothstep(
                    0.0,
                    0.95,
                    k
                );

                float3 tailTint = lerp(
                    tailColor,
                    headColor,
                    gradient
                );

                // Slight additional atmospheric fading.
                float tailIntensity = lerp(
                    0.55,
                    1.0,
                    gradient
                );

                streak *= tailIntensity;

                // =====================================
                // SHATTERING SHARD
                // =====================================

                float split = shard *
                    max(age - 0.48, 0.0) *
                    reach * 0.45;

                float asymmetry = 0.75 + 0.25 *
                    hash11(id + 71.2);

                [branch]
                if(split > 0.0)
                {
                    float k2;

                    float3 mid = normalize(
                        lerp(back, head, 0.45)
                    );

                    float3 branchA = normalize(
                        head + side * split * asymmetry
                    );

                    float3 branchB = normalize(
                        head - side * split *
                        (2.0 - asymmetry)
                    );

                    float streakA = streakAt(
                        dir,
                        mid,
                        branchA,
                        width * 0.65,
                        k2
                    );

                    float streakB = streakAt(
                        dir,
                        mid,
                        branchB,
                        width * 0.50,
                        k2
                    );

                    streak +=
                        (streakA + streakB) * 0.55;
                }

                // =====================================
                // METEOR HEAD GLOW
                // =====================================

                float3 toHead = dir - head;
                float headDist = length(toHead);

                float halo = exp(
                    -headDist /
                    (pixel * (7.0 + big * 16.0))
                );

                float innerGlow = exp(
                    -headDist /
                    (pixel * (2.5 + big * 5.0))
                );

                float core = exp(
                    -headDist / (pixel * 1.1)
                );

                float glow = halo *
                    (0.25 + big * 0.25);

                // Azura's star.
                [branch]
                if(azura > 0.5)
                {
                    float2 p = float2(
                        dot(toHead, travel),
                        dot(toHead, side)
                    ) / pixel;

                    float angle = atan2(p.y, p.x);
                    float radius = length(p);

                    float rays = 0.0;

                    rays += pow(
                        abs(cos(angle * 4.0 + 0.25)),
                        5.0
                    ) * 0.35;

                    rays += pow(
                        abs(cos(angle * 3.0 - 0.65)),
                        7.0
                    ) * 0.15;

                    float radial = exp(
                        -radius / 13.0
                    );

                    float shimmer = 0.94 + 0.06 *
                        sin(time * 3.2 + id * 5.1);

                    glow += rays * radial *
                        shimmer * 0.40;

                    // Broad violet aura.
                    glow += exp(
                        -radius / 19.0
                    ) * 0.70;

                    // Lavender-white centre.
                    innerGlow += exp(
                        -radius / 2.0
                    ) * 0.8;
                }

                // Shard aura.
                [branch]
                if(shard > 0.5)
                {
                    glow += exp(
                        -headDist / (pixel * 12.0)
                    ) * 0.3;
                }

                float3 headLight =
                    tint * glow +
                    headColor * innerGlow * 0.65 +
                    float3(1.0, 0.96, 1.0) *
                    core * 0.35;

                // =====================================
                // AZURA'S GLITTERING TRAIL
                // =====================================

                float glitter = 0.0;

                [branch]
                if(azura > 0.5)
                {
                    // Individual particles are scattered
                    // along the trail, not arranged in cells.

                    [unroll]
                    for(int g = 0; g < 8; g++)
                    {
                        float gid = id + g * 17.31;

                        // Random position along the tail.
                        float along = lerp(
                            0.08,
                            0.98,
                            hash11(gid + 1.7)
                        );

                        // Random lateral dispersion.
                        float lateral = (
                            hash11(gid + 3.9) - 0.5
                        ) * width * 9.0;

                        // Each particle has its own position.
                        float3 particlePos = normalize(
                            lerp(back, head, along) +
                            side * lateral
                        );

                        // Varying particle sizes.
                        float particleSize = pixel *
                            lerp(
                                0.65,
                                1.8,
                                hash11(gid + 5.3)
                            );

                        // Slow, irregular twinkling.
                        float phase = hash11(gid + 7.1) *
                            6.2831853;

                        float speed = lerp(
                            2.0,
                            6.0,
                            hash11(gid + 9.7)
                        );

                        float twinkle = 0.35 + 0.65 *
                            pow(
                                0.5 + 0.5 *
                                sin(time * speed + phase),
                                3.0
                            );

                        // Individual soft spark.
                        float spark = glitterAt(
                            dir,
                            particlePos,
                            particleSize,
                            twinkle
                        );

                        // Distant particles are dimmer.
                        float particleFade = lerp(
                            0.45,
                            1.0,
                            hash11(gid + 11.3)
                        );

                        glitter += spark * particleFade;
                    }

                    // Subtle continuous violet dust.
                    float dust = streakAt(
                        dir,
                        back,
                        head,
                        width * 2.5,
                        k
                    );

                    glitter += dust * 0.10;

                    // Avoid an overly uniform particle band.
                    glitter *= 0.75;
                }

                // =====================================
                // FIREBALL AND SHARD EMBERS
                // =====================================

                float embers = 0.0;

                [branch]
                if(big + shard > 0.5)
                {
                    float3 rel = dir - back;
                    float3 seg = head - back;

                    float len = max(
                        length(seg),
                        0.0001
                    );

                    float2 p = float2(
                        dot(rel, seg) / len,
                        dot(rel, side)
                    ) / (pixel * 5.0);

                    float2 cell = floor(p);

                    float h = hash11(
                        cell.x * 17.0 +
                        cell.y * 59.0 +
                        id
                    );

                    float2 spot = frac(p) - 0.5;

                    float along = p.x *
                        pixel * 5.0 / len;

                    embers =
                        saturate(
                            1.0 - length(spot) * 3.0
                        ) *
                        step(0.65, h) *
                        step(0.0, along) *
                        step(along, 1.0) *
                        along *
                        exp(-abs(p.y) / 1.8) *
                        (
                            0.5 + 0.5 *
                            sin(time * 12.0 + h * 40.0)
                        );
                }

                // =====================================
                // FINAL LIGHT ACCUMULATION
                // =====================================

                float3 meteorLight =
                    tailTint * streak +
                    headLight +
                    tint * embers +
                    float3(0.78, 0.58, 1.0) * glitter;

                light += meteorLight *
                    fade *
                    flicker *
                    lerp(0.55, 1.0, variation) *
                    (1.0 + big * 0.8);
            }
        }
    }

    scene.rgb += saturate(
        light * meteorBrightness
    ) * mask * (
        1.0 - saturate(scene.rgb)
    );

    return scene;
}

technique T0
<
    string MGEinterface = "MGE XE 0";
    string category = "atmosphere";
>
{
    pass
    {
        PixelShader = compile ps_3_0 meteorPS();
    }
}
