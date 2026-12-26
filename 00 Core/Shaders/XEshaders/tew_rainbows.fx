int mgeflags = 9;

// ============================================================
// tew_rainbows.fx - MGE XE
// Sun rainbows with an alien cast.
// Lua-fed by Watch the Skies MWSE service.
// ============================================================

float3 eyepos, eyevec;
float4x4 mview;
float4x4 mproj;
float3 sunpos;
float3 fogcol;
float sunvis;
float time;
float2 rcpres;
bool isInterior;
bool isUnderwater;

texture lastshader;
texture depthframe;

sampler s0 = sampler_state {
    texture = <lastshader>;
    addressu = clamp; addressv = clamp;
    magfilter = point; minfilter = point;
};

sampler s2 = sampler_state {
    texture = <depthframe>;
    addressu = clamp; addressv = clamp;
    magfilter = linear; minfilter = linear;
};

// Same image with linear filtering, for the blur.
sampler s1 = sampler_state {
    texture = <lastshader>;
    addressu = clamp; addressv = clamp;
    magfilter = linear; minfilter = linear;
};

float4 sample0(sampler2D s, float2 t) {
    return tex2Dlod(s, float4(t, 0.0, 0.0));
}

float3 toWorld(float2 tex) {
    float3 v = float3(mview[0][2], mview[1][2], mview[2][2]);
    v += (1.0 / mproj[0][0] * (2.0 * tex.x - 1.0)).xxx * float3(mview[0][0], mview[1][0], mview[2][0]);
    v += (-1.0 / mproj[1][1] * (2.0 * tex.y - 1.0)).xxx * float3(mview[0][1], mview[1][1], mview[2][1]);
    return v;
}

// ---------------- Lua-fed uniforms ----------------

float rainDroplets = 0.0;
float rainFogginess = 0.0;
float rainWindSpeed = 0.0;
float rainbowAshTint = 0.0;

// NEW: Uncanny / Atmospheric controls
float uncannyFactor = 0.75;         // 0.0 = realistic, 1.0 = full Morrowind alien feel
float supernumeraryStrength = 0.0;  // DISABLED: Concentric rings removed per request

// ---------------- General ----------------

bool rainbowTestMode = false;

float rainbowIntensity = 1.02;
float rainbowSaturation = 0.67;
float rainbowBrightness = 0.18;
float colourBoost = 1.15;           // colour without extra brightness

// ---------------- Lens: what the bow does to the view ----------------

float lensBlur = 11.0;              // blur radius in pixels at 1080p
float lensBend = 10.0;              // how far the view is pushed, pixels at 1080p
float lensSplit = 0.35;             // red/blue separation of the bent view

// ---------------- Alien details ----------------

float threadAmount = 0.55;          // fine filaments across the band
float seamDepth = 0.55;             // thin dark crack along the bow
float pulseAmount = 0.35;           // slow light crawling along the arc

// ---------------- Colour mood ----------------

float fogTintAmount = 0.25;
float ashTintAmount = 0.75;

// ---------------- Physical Geometry ----------------

float violetAngle = 40.0;
float redAngle = 42.0;
float angularSoftness = 2.0;

float maxSunElevation = 42.0;
float sunElevationFade = 2.3;

float horizonCutoff = -10.0;
float horizonSoftness = 4.0;

// ---------------- Weather ----------------

bool requireWetWeather = true;
float minSunVisibility = 0.005;
float fullSunVisibility = 0.22;

// ---------------- Occlusion ----------------

bool rainbowSkyOnly = true;
float cloudContrast = 0.35;

float hazeStart = 6000.0;
float hazeFull = 40000.0;
float hazeAmount = 0.45;

static const float SKY_DEPTH_LOW = 5000000.0;
static const float SKY_DEPTH_HIGH = 10000000.0;

// ---------------- Atmosphere ----------------

bool breakupEnabled = true;
float breakupAmount = 0.30;
float breakupScale = 3.0;
float breakupSpeed = 0.08;

// ---------------- Secondary Bow ----------------

bool secondaryEnabled = true;
float secondaryStrength = 0.12;
float secondaryRedAngle = 50.5;
float secondaryVioletAngle = 53.5;

bool darkBandEnabled = false;
float darkBandStrength = 0.035;

float insideGlow = 0.025;

// ---------------- Constants ----------------

static const float PI = 3.14159265358979323846;
static const float RAD2DEG = 180.0 / PI;
static const float DEG2RAD = PI / 180.0;
static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);

// ---------------- Noise helpers ----------------

float hash21(float2 p) {
    p = frac(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return frac(p.x * p.y);
}

float noise2D(float2 p) {
    float2 i = floor(p);
    float2 f = frac(p);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    float2 u = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
}

float fbm2(float2 p) {
    float n = 0.0;
    n += noise2D(p) * 0.57;
    n += noise2D(p * 2.03 + float2(17.2, 9.1)) * 0.29;
    n += noise2D(p * 4.07 + float2(3.7, 25.4)) * 0.14;
    return n;
}

// ---------------- Rainbow helpers ----------------

float bell(float x, float centre, float width) {
    float d = (x - centre) / max(width, 0.0001);
    return exp(-d * d);
}

// Morrowind-specific uncanny spectrum
float3 morrowindSpectrum(float t, float localSaturation, float uncanny) {
    float3 colour = 0.0;

    colour += lerp(float3(0.48, 0.08, 0.95), float3(0.65, 0.10, 0.55), uncanny) * bell(t, 0.03, 0.145);
    colour += lerp(float3(0.10, 0.22, 1.00), float3(0.00, 0.65, 0.75), uncanny) * bell(t, 0.19, 0.150);
    colour += lerp(float3(0.06, 1.00, 0.20), float3(0.45, 0.85, 0.10), uncanny) * bell(t, 0.35, 0.150);
    colour += lerp(float3(1.00, 0.94, 0.04), float3(0.90, 0.80, 0.20), uncanny) * bell(t, 0.51, 0.150);
    colour += lerp(float3(1.00, 0.39, 0.015), float3(0.90, 0.40, 0.10), uncanny) * bell(t, 0.67, 0.145);
    colour += lerp(float3(1.00, 0.035, 0.015), float3(0.75, 0.05, 0.05), uncanny) * bell(t, 0.83, 0.145);
    colour += lerp(float3(0.80, 0.02, 0.01), float3(0.60, 0.02, 0.02), uncanny) * bell(t, 0.98, 0.145);

    float peak = max(max(colour.r, colour.g), colour.b);
    colour /= max(peak, 0.0001);
    colour = lerp(float3(1.0, 1.0, 1.0), colour, localSaturation);
    return colour * rainbowBrightness;
}

float angularBand(float angleDegrees, float innerAngle, float outerAngle, float softness) {
    float lower = smoothstep(innerAngle - softness, innerAngle, angleDegrees);
    float upper = 1.0 - smoothstep(outerAngle, outerAngle + softness, angleDegrees);
    return lower * upper;
}

// Blurs and bends the view behind the bow. Much closer objects are not
// sampled, so foreground silhouettes don't smear into the sky.
float3 lensView(float2 tex, float2 outward, float amount, float depth) {
    float scale = amount / (rcpres.y * 1080.0);
    float2 bent = tex + outward * rcpres * lensBend * scale;

    float3 total = float3(0.0, 0.0, 0.0);
    float count = 0.0;

    for (int i = 0; i < 12; i++) {
        float r = sqrt((float(i) + 0.5) / 12.0);
        float a = float(i) * 2.39996;
        float2 uv = bent + float2(cos(a), sin(a)) * r * rcpres * lensBlur * scale;

        if (sample0(s2, uv).r > min(depth * 0.5, hazeStart)) {
            float2 split = outward * rcpres * lensBend * lensSplit * scale;
            total.r += sample0(s1, uv + split).r;
            total.g += sample0(s1, uv).g;
            total.b += sample0(s1, uv - split).b;
            count += 1.0;
        }
    }

    return count > 0.0 ? total / count : sample0(s1, tex).rgb;
}

// ---------------- Main pass ----------------

float4 rainbowPS(float2 tex : TEXCOORD0, float2 vpos : VPOS) : COLOR0 {
    float4 scene = tex2D(s0, tex);

    if (isInterior || isUnderwater) {
        return scene;
    }

    float depth = sample0(s2, tex).r;
    float3 dir = toWorld(tex);
    float3 dirN = normalize(dir);

    float3 sunDir = (dot(sunpos, sunpos) > 0.0001) ? normalize(sunpos) : float3(0, 0, 1);

    float sunElevation = asin(clamp(sunDir.z, -1.0, 1.0)) * RAD2DEG;
    float viewElevation = asin(clamp(dirN.z, -1.0, 1.0)) * RAD2DEG;
    
    float sunAngle = acos(clamp(dot(dirN, -sunDir), -1.0, 1.0)) * RAD2DEG;

    // NEW: Organic squiggle warp for uncanny feel (replaces harsh shimmer)
    float effectiveSunAngle = sunAngle;
    if (uncannyFactor > 0.0) {
        float wave = sin(dirN.x * 2.5 + dirN.y * 2.0 + time * 0.3) * 0.5 + 0.5;
        float n = noise2D(dirN.xy * 1.2 + time * 0.1);
        float warp = (wave * 0.7 + n * 0.3 - 0.5) * 3.0 * uncannyFactor; 
        effectiveSunAngle += warp;
    }

    float2 slope = float2(ddx(effectiveSunAngle), ddy(effectiveSunAngle));
    float2 outward = slope / max(length(slope), 0.000001);

    // Position around the arc as a point on a circle, so there is no seam.
    float3 side = normalize(cross(-sunDir, float3(0.0, 0.001, 1.0)));
    float3 up = cross(side, -sunDir);
    float2 ring = float2(dot(dirN, side), dot(dirN, up));
    ring /= max(length(ring), 0.0001);

    // ---------------- Sun geometry ----------------

    float primaryInner = min(violetAngle, redAngle - 0.01);
    float primaryOuter = max(redAngle, primaryInner + 0.01);

    float primaryT = saturate((effectiveSunAngle - primaryInner) / (primaryOuter - primaryInner));
    float primaryAlpha = angularBand(effectiveSunAngle, primaryInner, primaryOuter, angularSoftness);

    // REMOVED: Supernumerary bows (concentric rings) per request

    float horizonMask = smoothstep(horizonCutoff - horizonSoftness, horizonCutoff + horizonSoftness, viewElevation);
    float sunriseMask = smoothstep(-1.0, 1.5, sunElevation);
    float highSunMask = 1.0 - smoothstep(maxSunElevation - sunElevationFade, maxSunElevation, sunElevation);
    
    float weatherMask = requireWetWeather ? saturate(rainDroplets) : 1.0;
    float directSunMask = smoothstep(minSunVisibility, max(fullSunVisibility, minSunVisibility + 0.001), sunvis);
    float sunSourceMask = sunriseMask * highSunMask * directSunMask;

    if (rainbowTestMode) {
        sunSourceMask = 1.0;
        weatherMask = 1.0;
    }

    // ---------------- Depth ----------------

    float depthMask = 1.0;
    if (rainbowSkyOnly) {
        float dist = depth * length(dir);
        float haze = smoothstep(hazeStart, hazeFull, dist) * hazeAmount;
        depthMask = lerp(haze, 1.0, smoothstep(SKY_DEPTH_LOW, SKY_DEPTH_HIGH, depth));
    }

    // ---------------- Atmospheric breakup ----------------

    float atmosphericMask = 1.0;
    if (breakupEnabled) {
        float2 noisePos = (dirN.xy + dirN.z * float2(0.37, 0.81)) * breakupScale;
        // Wind is not multiplied into time: as it fades, the pattern would jump.
        noisePos += time * breakupSpeed * float2(0.2, 0.08);
        float n = fbm2(noisePos);
        float patchy = 0.30 + 0.70 * smoothstep(0.22, 0.82, n);
        atmosphericMask = lerp(1.0, patchy, breakupAmount);
    }

    // ---------------- Fog and contrast ----------------

    float luminance = dot(max(scene.rgb, 0.0), LUMA);
    float contrastBoost = lerp(1.0, lerp(1.34, 0.66, smoothstep(0.18, 0.92, luminance)), cloudContrast);
    float fogFactor = saturate(rainFogginess);
    
    float localSaturation = lerp(rainbowSaturation, 0.42, fogFactor);
    float fogVisibility = lerp(1.0, 0.68, fogFactor);
    float fogColourBlend = fogFactor * 0.16;

    float commonMask = weatherMask * horizonMask * depthMask * atmosphericMask * contrastBoost * fogVisibility;

    // ---------------- Lens ----------------

    float lens = angularBand(effectiveSunAngle, primaryInner - 0.5, primaryOuter + 0.5, angularSoftness * 1.5)
               * sunSourceMask * weatherMask * horizonMask
               * smoothstep(hazeStart, hazeStart * 2.0, depth * length(dir));

    if (lens > 0.01) {
        // A slow shiver, so the view behind seems to move like liquid.
        float shiver = 1.0 + 0.5 * uncannyFactor * sin(effectiveSunAngle * 2.5 - time * 0.7);
        float3 behind = lensView(tex, outward * shiver, lens, depth);
        scene.rgb = lerp(scene.rgb, behind, saturate(lens * 1.5));
    }

    // ========================================================
    // SUN RAINBOW
    // ========================================================

    primaryAlpha *= rainbowIntensity * sunSourceMask * commonMask;

    float secondaryAlpha = 0.0;
    float secondaryT = 0.0;
    float secondaryInner = min(secondaryRedAngle, secondaryVioletAngle - 0.01);
    float secondaryOuter = max(secondaryVioletAngle, secondaryInner + 0.01);

    if (secondaryEnabled) {
        secondaryT = saturate((effectiveSunAngle - secondaryInner) / (secondaryOuter - secondaryInner));
        secondaryAlpha = angularBand(effectiveSunAngle, secondaryInner, secondaryOuter, angularSoftness * 1.25);
        secondaryAlpha *= rainbowIntensity * secondaryStrength * sunSourceMask * commonMask;
    }

    // ---------------- Alexander's dark band ----------------

    if (secondaryEnabled && darkBandEnabled) {
        float darkStart = primaryOuter + angularSoftness * 1.5;
        float darkEnd = secondaryInner - angularSoftness * 1.5;
        float darkBand = smoothstep(darkStart, darkStart + 1.0, effectiveSunAngle) * 
                         (1.0 - smoothstep(darkEnd - 1.0, darkEnd, effectiveSunAngle));
        darkBand *= sunSourceMask * commonMask * darkBandStrength;
        scene.rgb *= 1.0 - saturate(darkBand);
    }

    float3 primaryColour = morrowindSpectrum(primaryT, localSaturation, uncannyFactor);
    float3 secondaryColour = morrowindSpectrum(1.0 - secondaryT, localSaturation * 0.85, uncannyFactor);

    float primaryGlow = exp(-pow((primaryT - 0.5) / 0.72, 2.0));
    float secondaryGlow = exp(-pow((secondaryT - 0.5) / 0.72, 2.0));

    primaryColour = lerp(primaryColour, float3(1.0, 1.0, 1.0), primaryGlow * 0.035);
    secondaryColour = lerp(secondaryColour, float3(1.0, 1.0, 1.0), secondaryGlow * 0.025);
    primaryColour = lerp(primaryColour, scene.rgb, fogColourBlend);
    secondaryColour = lerp(secondaryColour, scene.rgb, fogColourBlend);

    float threads = noise2D(ring * 38.0 + float2(time * 0.1, effectiveSunAngle * 0.15));
    float threadMask = lerp(1.0, 0.45 + 1.10 * threads, threadAmount * uncannyFactor);

    float seamCentre = lerp(primaryInner, primaryOuter, 0.45)
                     + (noise2D(ring * 11.0 - time * 0.035) - 0.5) * 0.9;
    float seamMask = 1.0 - seamDepth * uncannyFactor * bell(effectiveSunAngle, seamCentre, 0.22);

    float pulse = noise2D(ring * 5.0 + float2(time * 0.25, -time * 0.18));
    float pulseMask = 1.0 + pulseAmount * uncannyFactor * (smoothstep(0.45, 0.85, pulse) * 2.0 - 0.5);

    float3 rainbowLight = primaryColour * primaryAlpha * threadMask * seamMask * pulseMask
                        + secondaryColour * secondaryAlpha * (2.0 - threadMask);

    float inside = smoothstep(25.0, 40.0, sunAngle) * (1.0 - smoothstep(39.0, 42.0, sunAngle));
    rainbowLight += inside * insideGlow * rainbowIntensity * sunSourceMask * commonMask;

    float lowSun = 1.0 - smoothstep(2.0, 18.0, sunElevation);
    rainbowLight *= lerp(float3(1, 1, 1), float3(1.0, 0.65, 0.40), lowSun);

    // ---------------- Ash tint ----------------

    float ashLuma = dot(rainbowLight, LUMA);
    float3 ashLight = ashLuma * float3(1.70, 0.70, 0.45);
    rainbowLight = lerp(rainbowLight, ashLight, saturate(rainbowAshTint) * ashTintAmount);

    // ---------------- Weather fog hue ----------------

    float3 fogHue = clamp(fogcol / max(dot(fogcol, LUMA), 0.05), 0.0, 2.0);
    rainbowLight *= lerp(float3(1, 1, 1), fogHue, fogTintAmount);

    // ---------------- Final composite ----------------

    float3 baseLdr = saturate(scene.rgb);
    float3 hdrExcess = max(scene.rgb - 1.0, 0.0);
    float3 screened = 1.0 - (1.0 - baseLdr) * (1.0 - saturate(rainbowLight));
    // Screen blending alone washes colours out on a bright sky.
    float3 chroma = rainbowLight - dot(rainbowLight, LUMA) * float3(1.0, 1.0, 1.0);
    screened = saturate(screened + chroma * colourBoost);

    scene.rgb = screened + hdrExcess;

    return scene;
}

technique T0 <
    string MGEinterface = "MGE XE 0";
    string category = "atmosphere";
>
{
    pass {
        PixelShader = compile ps_3_0 rainbowPS();
    }
}