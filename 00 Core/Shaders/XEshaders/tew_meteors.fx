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

// Testing: 0 = normal. 1-6 makes every meteor that type:
// 1 Azura, 2 shard, 3 Heart of Lorkhan, 4 Dwemer, 5 soul braid, 6 Sheogorath.
#define FORCE_KIND    0
// Set to 0 first if the compiler runs out of registers again.
#define ENABLE_SPARKS 1

// Trail tuning.
#define TRAVEL     0.78   // share of the lifetime the head is moving
#define BURN_TIME  0.45   // how long each bit of trail keeps burning (share of life)
#define TRAIL_GROW 3.8    // how much the trail widens as it burns
#define BREAKUP    0.65   // 0 = smooth trail, 1 = ragged smoky trail

float hash11(float p)
{
    p = frac(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return frac(p);
}

// Smooth value noise, all four corners hashed at once to save registers.
float vnoise(float2 p)
{
    float2 i = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);

    float4 h = frac(
        (i.x + i.y * 57.0 + float4(0.0, 1.0, 57.0, 58.0)) * 0.1031);
    h *= h + 33.33;
    h *= h + h;
    h = frac(h);

    float2 m = lerp(h.xz, h.yw, f.x);
    return lerp(m.x, m.y, f.y);
}

float3 toWorld(float2 tex)
{
    float3 v = float3(mview[0][2], mview[1][2], mview[2][2]);

    v += (2.0 * tex.x - 1.0) / mproj[0][0] *
        float3(mview[0][0], mview[1][0], mview[2][0]);

    v -= (2.0 * tex.y - 1.0) / mproj[1][1] *
        float3(mview[0][1], mview[1][1], mview[2][1]);

    return v;
}

// Head motion in two speeds. knee = (time share, distance share).
float posAt(float t, float2 knee)
{
    return t < knee.x
        ? t * knee.y / knee.x
        : knee.y + (t - knee.x) * (1.0 - knee.y) / (1.0 - knee.x);
}

// Inverse: when the head passed a point.
float timeAt(float x, float2 knee)
{
    return x < knee.y
        ? x * knee.x / knee.y
        : knee.x + (x - knee.y) * (1.0 - knee.x) / (1.0 - knee.y);
}

// Burning trail in path coordinates (angle along, angle across).
// Each point ignites when the head passes it, then grows, blurs and fades.
// Noise is fixed to the sky, so the trail doesn't swim.
float3 burnTrail(
    float along, float across,
    float headAlong, float endAlong,
    float age, float width, float pixel, float seed, float2 knee,
    float3 hot, float3 mid, float3 ember)
{
    float3 result = float3(0, 0, 0);

    float since = age - timeAt(along / endAlong, knee) * TRAVEL;

    [branch]
    if(along > 0.0 && since > -0.02 && since < BURN_TIME &&
       abs(across) < pixel * 45.0)
    {
        float burn = saturate(since / BURN_TIME);

        // Gentle bending, only in the older smoke.
        across +=
            sin(along / (pixel * 37.0) + seed) *
            sin(along / (pixel * 89.0) + seed * 2.0) *
            pixel * 3.0 * burn;

        float w = width * (1.0 + TRAIL_GROW * burn);
        float x = across / w;

        // Long thin filaments that stretch as the trail widens.
        float2 q = float2(along / (pixel * 26.0), x * 1.8) + seed;

        float turb =
            vnoise(q) * 0.65 +
            vnoise(q * float2(2.7, 2.1) + 17.0) * 0.35;

        float body = exp(-x * x);
        float haze = exp(-x * x * 0.18) * 0.18 * burn;

        float ragged = lerp(
            1.0,
            smoothstep(0.15, 0.85, turb) * 1.8,
            saturate(burn * 1.4) * BREAKUP);

        body = body * ragged + exp(-x * x * 7.0) * (1.0 - burn) * 0.45;

        // Spreading out also dims it.
        float amp =
            pow(1.0 - burn, 1.6) *
            lerp(1.0, width / w, 0.55) *
            smoothstep(0.0, endAlong * 0.25, along) *
            (1.0 - smoothstep(
                headAlong - pixel - endAlong * 0.45 *
                    smoothstep(TRAVEL - 0.22, TRAVEL + 0.10, age),
                headAlong + pixel * 2.0,
                along));

        // White hot -> meteor colour -> dying ember.
        float3 col = lerp(hot, mid, smoothstep(0.0, 0.22, burn));
        col = lerp(col, ember, smoothstep(0.22, 0.75, burn));

        result = col * (body + haze) * amp;
    }

    return result;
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
            // Rare magical types, 1 to 6 (see FORCE_KIND above).
            float kind = step(hash11(id + 41.3), meteorMagic) *
                (1.0 + floor(hash11(id + 43.9) * 5.999));

#if FORCE_KIND > 0
            kind = FORCE_KIND;
#endif

            float azura = step(abs(kind - 1.0), 0.5);
            float shard = step(abs(kind - 2.0), 0.5);

            // x Heart, y Dwemer, z soul braid, w Sheogorath.
            float4 rare =
                step(abs(kind - float4(3.0, 4.0, 5.0, 6.0)), 0.5);

            float big = max(
                step(hash11(id + 7.1), fireballChance),
                azura) * (1.0 - rare.x);

            float slowBurn = step(0.78, hash11(id + 53.7));

            float normalLife =
                lerp(0.8, 1.6, hash11(id + 2.3)) * (1.0 + big * 1.5);

            float slowLife =
                lerp(3.0, 5.0, hash11(id + 57.1)) * (1.0 + big * 0.5);

            // Never longer than the slot, or the meteor pops off mid-flight.
            float life = min(
                lerp(normalLife, slowLife, slowBurn) *
                    lerp(0.6, 1.5, hash11(id + 61.7)),
                period * 0.98);

            float delay = hash11(id + 3.7) * max(period - life, 0.0);

            float age = (frac(clock) * period - delay) / life;

            [branch]
            if(age > 0.0 && age < 1.0)
            {
                float az = hash11(id + 11.9) * 6.2831853;
                float z = lerp(0.20, 0.95, hash11(id + 17.3));

                float3 start = float3(
                    sqrt(1.0 - z * z) * float2(sin(az), cos(az)),
                    z);

                // Shared radiant. Kept exactly perpendicular to start.
                float3 travel =
                    start * dot(start, radiant) - radiant + 0.0001;

                travel = normalize(travel - start * dot(travel, start));

                float3 side = cross(start, travel);

                float reach = lerp(0.18, 0.50, hash11(id + 23.1)) *
                    (1.0 + big * 0.6) *
                    (1.0 + slowBurn * 0.35);

                // Path coordinates of this pixel. No chord shortcut, so the
                // trail stays on the same line the whole time.
                float along = atan2(dot(dir, travel), dot(dir, start));
                float across = dot(dir, side);

                float endAlong = atan(reach);
                // Below 0.5 it speeds up halfway, above 0.5 it slows down.
                float2 knee = float2(
                    0.5, lerp(0.32, 0.70, hash11(id + 67.3)));

                // The shard bursts forward, twice as fast, once it splits.
                knee = lerp(knee, float2(0.65, 0.48), shard);

                float headAlong =
                    endAlong * posAt(saturate(age / TRAVEL), knee);

                float3 head =
                    start * cos(headAlong) + travel * sin(headAlong);

                float width = pixel * (0.85 + big * 1.0);

                float fadeIn = smoothstep(0.0, 0.08, age);
                float headFade = fadeIn *
                    (1.0 - smoothstep(TRAVEL - 0.16, TRAVEL + 0.14, age));
                float trailFade = fadeIn *
                    (1.0 - smoothstep(0.85, 1.0, age));

                float variation = hash11(id + 31.3);

                float flicker = 0.95 + 0.05 *
                    sin(time * (4.0 + variation * 3.0) + id * 2.7);

                // Colours.
                float3 tint = lerp(
                    float3(0.78, 0.86, 1.0),
                    float3(1.0, 0.82, 0.60),
                    step(0.7, hash11(id + 29.7)));

                tint = lerp(tint, float3(0.55, 1.0, 0.75), big);
                tint = lerp(tint, float3(0.72, 0.52, 1.0), azura);
                tint = lerp(tint, float3(0.58, 0.72, 1.0), shard);

                float3 headColor =
                    lerp(tint, float3(1.0, 0.95, 0.86), 0.65);

                headColor = lerp(headColor, float3(1.0, 0.88, 0.65), big);
                headColor = lerp(headColor, float3(0.95, 0.85, 1.0), azura);
                headColor = lerp(headColor, float3(0.85, 0.95, 1.0), shard);

                // Ember colour at the old end of the trail.
                float3 ember = float3(0.55, 0.20, 0.10);
                ember = lerp(ember, float3(0.25, 0.13, 0.55), azura);
                ember = lerp(ember, float3(0.22, 0.34, 0.65), shard);

                [branch]
                if(kind > 2.5)
                {
                    // Heart: blood red. Dwemer: brass.
                    // Soul: cold cyan. Sheogorath: orchid.
                    tint =
                        rare.x * float3(1.0, 0.18, 0.10) +
                        rare.y * float3(1.0, 0.72, 0.28) +
                        rare.z * float3(0.30, 0.85, 1.0) +
                        rare.w * float3(0.95, 0.45, 0.90);

                    headColor = lerp(tint, float3(1.0, 0.95, 0.85), 0.55);

                    ember =
                        rare.x * float3(0.35, 0.02, 0.02) +
                        rare.y * float3(0.30, 0.22, 0.08) +
                        rare.z * float3(0.22, 0.10, 0.55) +
                        rare.w * float3(0.20, 0.55, 0.30);
                }

                float seed = frac(id * 0.137) * 61.0;

                float trailAcross = across;
                float trailWidth = width;
                float trailGain = 1.0;

                // Shattering shard: the path forks smoothly in two.
                // The distance is folded around the middle of the fork,
                // with no switching between branches, so no seams.
                [branch]
                if(shard > 0.5)
                {
                    float t = max(along - endAlong * 0.48, 0.0);
                    float split = 0.45 * t * t / (t + pixel * 30.0);
                    float asymmetry = 0.75 + 0.25 * hash11(id + 71.2);

                    float d = across - split * (asymmetry - 1.0);
                    float soft = min(split, width * 1.5);

                    trailAcross =
                        sqrt(d * d + soft * soft) -
                        sqrt(split * split + soft * soft);

                    float opened = saturate(split / (pixel * 10.0));
                    trailWidth = width * (1.0 - 0.25 * opened);
                    trailGain = 1.0 - 0.25 * opened;
                }

                [branch]
                if(kind > 2.5)
                {
                    float older = saturate(
                        (age - timeAt(along / endAlong, knee) * TRAVEL) / BURN_TIME);

                    // Soul braid: two intertwined strands.
                    if(rare.z > 0.5)
                    {
                        trailAcross = abs(across) - abs(
                            sin(along / (pixel * 22.0) + seed)) *
                            pixel * (1.5 + 8.0 * older);
                        trailWidth = width * 0.75;
                    }

                    // Sheogorath: the path can't make up its mind.
                    trailAcross += rare.w *
                        sin(along / (pixel * 45.0) + seed) *
                        pixel * 9.0 * older;

                    // Heart throbs, Dwemer engine misfires in bursts.
                    trailGain +=
                        rare.x * 0.45 * pow(
                            0.5 + 0.5 * sin(along / (pixel * 80.0)), 6.0) +
                        rare.y * 2.2 * pow(
                            0.5 + 0.5 * sin(along / (pixel * 34.0)), 16.0);
                }

                float3 trail = burnTrail(
                    along, trailAcross, headAlong, endAlong,
                    age, trailWidth, pixel, seed, knee,
                    headColor, tint, ember) * trailGain;

                // Sheogorath: colours drift along the trail.
                trail *= lerp(
                    float3(1.0, 1.0, 1.0),
                    0.35 + 1.3 * (0.5 + 0.5 * cos(
                        along / (pixel * 70.0) + float3(0.0, 2.1, 4.2))),
                    rare.w);

                // Head glow.
                float3 toHead = dir - head;
                float headDist = length(toHead);

                float halo = exp(-headDist / (pixel * (7.0 + big * 16.0)));
                float innerGlow = exp(-headDist / (pixel * (2.5 + big * 5.0)));
                float core = exp(-headDist / (pixel * 1.1));

                float glow = halo * (0.25 + big * 0.25);

                // Azura's star.
                [branch]
                if(azura > 0.5)
                {
                    float2 p = float2(
                        dot(toHead, travel),
                        dot(toHead, side)) / pixel;

                    float angle = atan2(p.y, p.x);
                    float radius = length(p);

                    float rays =
                        pow(abs(cos(angle * 4.0 + 0.25)), 5.0) * 0.35 +
                        pow(abs(cos(angle * 3.0 - 0.65)), 7.0) * 0.15;

                    float shimmer = 0.94 + 0.06 * sin(time * 3.2 + id * 5.1);

                    glow += rays * exp(-radius / 13.0) * shimmer * 0.40;
                    glow += exp(-radius / 19.0) * 0.70;
                    innerGlow += exp(-radius / 2.0) * 0.8;
                }

                // Shard aura.
                [branch]
                if(shard > 0.5)
                {
                    glow += exp(-headDist / (pixel * 12.0)) * 0.3;
                }

                [branch]
                if(rare.x > 0.5)
                {
                    // Double heartbeat.
                    glow *= 1.0 +
                        0.6 * pow(saturate(sin(time * 5.2)), 12.0) +
                        0.35 * pow(saturate(sin(time * 5.2 - 1.1)), 12.0);
                }

                [branch]
                if(rare.y > 0.5)
                {
                    // Thin brass ring, like a Dwemer mechanism.
                    float ring = (headDist / pixel - 11.0) / 1.3;
                    glow += exp(-ring * ring) * 0.30;
                }

                float3 headLight =
                    tint * glow +
                    headColor * innerGlow * 0.65 +
                    float3(1.0, 0.96, 1.0) * core * 0.35;

                // Soft sparks shed by magical meteors and fireballs.
                float3 sparks = float3(0, 0, 0);

#if ENABLE_SPARKS
                [branch]
                if((big + shard > 0.5 || kind > 2.5) &&
                   abs(across) < pixel * 60.0)
                {
                    [loop]
                    for(int g = 0; g < 8; g++)
                    {
                        float gid = id + g * 17.31;

                        float pos = lerp(0.08, 0.95, hash11(gid + 1.7));
                        float since = age - timeAt(pos, knee) * TRAVEL;
                        float burn = saturate(since / 0.55);

                        float lateral = (hash11(gid + 3.9) - 0.5) *
                            width * (3.0 + 10.0 * burn);

                        float2 d = float2(
                            along - pos * endAlong,
                            across - lateral);

                        float radius = pixel *
                            lerp(0.9, 2.0, hash11(gid + 5.3));

                        float twinkle = 0.7 + 0.3 * sin(
                            time * lerp(2.0, 5.0, hash11(gid + 9.7)) +
                            hash11(gid + 7.1) * 6.2831853);

                        float r2 = dot(d, d) / (radius * radius);

                        float spark =
                            (exp(-r2) * 0.8 + exp(-r2 / 9.0) * 0.2) *
                            twinkle * (1.0 - burn) * step(0.0, since);

                        sparks += lerp(headColor, tint, burn) * spark * 0.7;
                    }
                }

#endif

                light += (
                        (trail + sparks) * trailFade +
                        headLight * headFade * flicker
                    ) *
                    lerp(0.55, 1.0, variation) *
                    (1.0 + big * 0.8) *
                    (1.0 - 0.35 * rare.x);
            }
        }
    }

    scene.rgb += (1.0 - exp(-light * meteorBrightness * 1.25)) *
        mask * (1.0 - saturate(scene.rgb));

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
