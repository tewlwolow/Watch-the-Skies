int mgeflags = 9;

// ============================================================
// tew_rainbows.fx - MGE XE
// One shader for regular and unusual bows; Lua selects the values.
// ============================================================

float3 eyepos, eyevec;
float4x4 mview;
float4x4 mproj;
float3 sunpos;
float3 fogcol;
float sunvis;
float time;
bool isInterior;
bool isUnderwater;

texture lastshader;
texture depthframe;

sampler s0 = sampler_state { texture = <lastshader>; addressu = clamp; addressv = clamp; magfilter = point; minfilter = point; };
sampler s2 = sampler_state { texture = <depthframe>; addressu = clamp; addressv = clamp; magfilter = linear; minfilter = linear; };

float3 toWorld(float2 tex) {
    float3 v = float3(mview[0][2], mview[1][2], mview[2][2]);
    v += (1.0 / mproj[0][0] * (2.0 * tex.x - 1.0)).xxx * float3(mview[0][0], mview[1][0], mview[2][0]);
    v += (-1.0 / mproj[1][1] * (2.0 * tex.y - 1.0)).xxx * float3(mview[0][1], mview[1][1], mview[2][1]);
    return v;
}

// ---------------- Lua-fed uniforms ----------------
float rainDroplets = 0.0;
float rainFogginess = 0.0;
float rainbowAshTint = 0.0;
bool rainbowTestMode = false;
float rainbowIntensity = 1.02;
float rainbowSaturation = 0.67;
float rainbowBrightness = 0.18;
float colourBoost = 1.15;
float fogTintAmount = 0.25;
float ashTintAmount = 0.75;
float maxSunElevation = 42.0;
float sunElevationFade = 2.3;
float horizonCutoff = -10.0;
float horizonSoftness = 4.0;
float minSunVisibility = 0.005;
float fullSunVisibility = 0.22;
float hazeStart = 6000.0;
float hazeFull = 40000.0;
float hazeAmount = 0.45;
float secondaryStrength = 0.12;
float uncannyFactor = 0.75;
float bowSeed = 0.37;
float bowBroken = 0.0;
float bowWeird = 0.0;
float bowForked = 0.0;

// Six colour stops, supplied by Lua once per shower.
float3 palette0 = float3(0.43, 0.11, 1.00);
float3 palette1 = float3(0.20, 0.47, 1.00);
float3 palette2 = float3(0.46, 1.00, 0.23);
float3 palette3 = float3(1.00, 0.65, 0.03);
float3 palette4 = float3(1.00, 0.15, 0.02);
float3 palette5 = float3(1.00, 0.03, 0.01);

static const float RAD2DEG = 57.2957795;
static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);

float3 gradient(float t) {
    float x = saturate(t) * 5.0;
    float3 colour = lerp(palette0, palette1, saturate(x));
    colour = lerp(colour, palette2, saturate(x - 1.0));
    colour = lerp(colour, palette3, saturate(x - 2.0));
    colour = lerp(colour, palette4, saturate(x - 3.0));
    return lerp(colour, palette5, saturate(x - 4.0));
}


float hash21(float2 p) {
    p = frac(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return frac(p.x * p.y);
}

float noise2D(float2 p) {
    float2 i = floor(p);
    float2 f = frac(p);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    float2 u = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
}

float trait(float k) {
    return hash21(float2(bowSeed * 37.0 + k * 1.7, k * 5.3 + bowSeed * 11.0));
}

float angularBand(float a, float inner, float outer, float softness) {
    return smoothstep(inner - softness, inner, a)
         * (1.0 - smoothstep(outer, outer + softness, a));
}

float4 rainbowPS(float2 tex : TEXCOORD0) : COLOR0 {
    float4 scene = tex2D(s0, tex);
    if (isInterior || isUnderwater || rainDroplets <= 0.001) return scene;

    float3 dir = toWorld(tex);
    float3 dirN = normalize(dir);
    float3 sunDir = normalize(sunpos);
    float cosAngle = dot(dirN, -sunDir);
    if (cosAngle < 0.40 || cosAngle > 0.93) return scene;

    float angle = acos(clamp(cosAngle, -1.0, 1.0)) * RAD2DEG;
    float sunElevation = asin(clamp(sunDir.z, -1.0, 1.0)) * RAD2DEG;
    float viewElevation = asin(clamp(dirN.z, -1.0, 1.0)) * RAD2DEG;

    float source = smoothstep(-1.0, 1.5, sunElevation)
                 * (1.0 - smoothstep(maxSunElevation - sunElevationFade, maxSunElevation, sunElevation))
                 * smoothstep(minSunVisibility, fullSunVisibility, sunvis);
    float weather = saturate(rainDroplets);
    if (rainbowTestMode) { source = 1.0; weather = 1.0; }

    float depth = tex2Dlod(s2, float4(tex, 0.0, 0.0)).r;
    float haze = smoothstep(hazeStart, hazeFull, depth * length(dir)) * hazeAmount;
    float sky = lerp(haze, 1.0, smoothstep(5000000.0, 10000000.0, depth));
    float fog = saturate(rainFogginess);
    float horizon = smoothstep(horizonCutoff - horizonSoftness, horizonCutoff + horizonSoftness, viewElevation);
    float commonMask = source * weather * sky * horizon * lerp(1.0, 0.68, fog);

    // Position around the arc. A stable per-shower seed drives the rare variants.
    float3 side = normalize(cross(-sunDir, float3(0.0, 0.001, 1.0)));
    float3 up = cross(side, -sunDir);
    float2 ring = float2(dot(dirN, side), dot(dirN, up));
    ring /= max(length(ring), 0.0001);
    float phi = atan2(ring.x, ring.y);

    float weird = saturate(max(bowWeird, max(bowBroken, bowForked)));
    float uncanny = uncannyFactor * weird;
    float rippleTrait = uncanny * lerp(0.3, 1.7, trait(1.0));
    float seamTrait = uncanny * 1.6 * smoothstep(0.35, 0.90, trait(2.0));
    float threadTrait = uncanny * 1.6 * smoothstep(0.20, 0.90, trait(3.0));
    float pulseTrait = uncanny * 2.0 * trait(4.0);
    float widthTrait = lerp(1.0, lerp(0.9, 1.45, trait(9.0)), weird);
    float weirdPatch = smoothstep(0.30, 0.70, noise2D(ring * 2.6 + bowSeed * 19.0 + time * 0.02));
    float ripple = noise2D(ring * 5.0 + bowSeed * 13.0 + float2(time * 0.035, -time * 0.021)) - 0.5;
    float effectiveAngle = angle + ripple * 4.0 * rippleTrait * (0.25 + 0.75 * weirdPatch);

    float inner = 38.6;
    float outer = 43.4;
    float middle = (inner + outer) * 0.5;
    effectiveAngle = middle + (effectiveAngle - middle) / widthTrait;

    // Broken bows lurch, swell unevenly, and have ragged missing sections.
    float presence = 1.0;
    float softness = 1.5;
    if (bowBroken > 0.001) {
        float p = phi + bowSeed * 7.0;
        float lurch = sin(p * 8.0 + time * 0.05) * 1.3
                    + (noise2D(float2(p * 4.5, time * 0.03)) - 0.5) * 7.0
                    + (noise2D(float2(p * 15.0, 3.1)) - 0.5) * 1.6;
        effectiveAngle += lurch * bowBroken;
        float swell = 0.7 + 1.8 * noise2D(float2(p * 3.3, 8.7));
        effectiveAngle = middle + (effectiveAngle - middle) / lerp(1.0, swell, bowBroken);
        softness *= 1.0 + 0.4 * bowBroken;
        float gaps = smoothstep(0.15, 0.50, noise2D(float2(p * 5.0, 21.4)));
        float ends = 1.0 - smoothstep(0.85, 1.45, abs(phi));
        presence = lerp(1.0, (0.12 + 0.88 * gaps) * ends * 1.15, bowBroken);
    }

    float primary = angularBand(effectiveAngle, inner, outer, softness) * presence;
    float t = saturate((effectiveAngle - inner + softness * 0.7) / (outer - inner + softness * 1.4));
    float secondary = angularBand(effectiveAngle, 50.5, 53.5, softness * 1.25)
                    * secondaryStrength * (1.0 - bowBroken);

    float saturation = lerp(rainbowSaturation, 0.42, fog);
    float slide = (weirdPatch - 0.5) * 0.24 * uncanny;
    float3 colour = lerp(float3(1.0, 1.0, 1.0), gradient(saturate(t + slide)), saturation);
    float3 secondaryColour = lerp(float3(1.0, 1.0, 1.0), gradient(1.0 - saturate((effectiveAngle - 50.5) / 3.0)), saturation * 0.85);

    // Fine threads, a moving pulse, and a dark seam give uncanny bows their texture.
    float threads = noise2D(ring * 38.0 + float2(time * 0.1, effectiveAngle * 0.15));
    float threadMask = lerp(1.0, 0.45 + 1.10 * threads, saturate(threadTrait));
    float seamCentre = lerp(inner, outer, 0.45) + (noise2D(ring * 11.0 - time * 0.035) - 0.5) * 0.9;
    float seamMask = 1.0 - saturate(0.55 * seamTrait) * weirdPatch
                           * exp(-pow((effectiveAngle - seamCentre) / 0.22, 2.0));
    float pulse = noise2D(ring * 5.0 + float2(time * 0.25, -time * 0.18));
    float pulseMask = 1.0 + 0.35 * pulseTrait * (smoothstep(0.45, 0.85, pulse) * 2.0 - 0.5);

    float3 light = colour * primary * threadMask * seamMask * pulseMask
                 + secondaryColour * secondary;

    // Forked bows peel off into a second, angled branch on one side of the arc.
    if (bowForked > 0.001) {
        float turn = trait(10.0) > 0.5 ? 1.0 : -1.0;
        float peel = smoothstep(-0.35, 0.75, phi * turn);
        float branchAngle = effectiveAngle + peel * 6.0;
        float branchT = saturate((branchAngle - inner + softness * 0.6) / (outer - inner + softness * 1.2));
        float branch = angularBand(branchAngle, inner, outer, softness * 0.8);
        float branchFade = smoothstep(0.05, 0.30, peel) * (1.0 - 0.45 * peel);
        light += gradient(branchT) * branch * branchFade * bowForked;
    }

    float lowSun = 1.0 - smoothstep(2.0, 18.0, sunElevation);
    light *= lerp(float3(1.0, 1.0, 1.0), float3(1.0, 0.65, 0.40), lowSun);
    light *= rainbowBrightness * commonMask * rainbowIntensity;
    light = lerp(light, dot(light, LUMA) * float3(1.70, 0.70, 0.45), saturate(rainbowAshTint) * ashTintAmount);
    float3 fogHue = clamp(fogcol / max(dot(fogcol, LUMA), 0.05), 0.0, 2.0);
    light *= lerp(float3(1.0, 1.0, 1.0), fogHue, fogTintAmount);

    // A restrained liquid-lens displacement is part of the uncanny variants.
    float2 lensOffset = normalize(ring) * ripple * 0.0015 * weird;
    float3 lensScene = tex2D(s0, saturate(tex + lensOffset)).rgb;
    scene.rgb = lerp(scene.rgb, lensScene, 0.35 * weird);

    float3 base = saturate(scene.rgb);
    float3 screened = 1.0 - (1.0 - base) * (1.0 - saturate(light));
    screened = saturate(screened + (light - dot(light, LUMA) * float3(1.0, 1.0, 1.0)) * colourBoost);
    scene.rgb = screened + max(scene.rgb - 1.0, 0.0);
    return scene;
}

technique T0 <
    string MGEinterface = "MGE XE 0";
    string category = "atmosphere";
>
{
    pass { PixelShader = compile ps_3_0 rainbowPS(); }
}
