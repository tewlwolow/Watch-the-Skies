int mgeflags = 9;

// ============================================================
// detd_rainbows.fx - MGE XE port of "detd_rainbows-1.omwfx"
// Original OpenMW shader by DetailDevil.
//
// Observer-centred physical rainbow opposite the real sun.
// Weather values are supplied by the Watch the Skies MWSE service.
//
// Lua-fed uniforms:
//   rainDroplets  - 0..1 wet-weather strength
//   rainFogginess - 0..1 atmospheric fog preset
//   rainWindSpeed - wind speed magnitude
// ============================================================

// ---------------- native MGE XE uniforms ----------------

float3 eyepos, eyevec;
float4x4 mview;
float4x4 mproj;
float3 sunpos;
float sunvis;
float time;
bool isInterior;
bool isUnderwater;

texture lastshader;
texture depthframe;

sampler s0 = sampler_state { texture = <lastshader>; addressu = clamp; addressv = clamp; magfilter = point; minfilter = point; };
sampler s2 = sampler_state { texture = <depthframe>; addressu = clamp; addressv = clamp; magfilter = linear; minfilter = linear; };

float4 sample0(sampler2D s, float2 t) {
    return tex2Dlod(s, float4(t, 0.0, 0.0));
}

float3 toWorld(float2 tex) {
    float3 v = float3(mview[0][2], mview[1][2], mview[2][2]);
    v += (1.0/mproj[0][0] * (2.0*tex.x-1.0)).xxx * float3(mview[0][0], mview[1][0], mview[2][0]);
    v += (-1.0/mproj[1][1] * (2.0*tex.y-1.0)).xxx * float3(mview[0][1], mview[1][1], mview[2][1]);
    return v;
}

// ---------------- Lua-fed weather uniforms ----------------

float rainDroplets = 1.0;
float rainFogginess = 0.0;
float rainWindSpeed = 0.0;

// ---------------- General ----------------

bool rainbowTestMode = false;

float rainbowIntensity = 1.0;    // Reduced from 2.0 for a softer arc.
float rainbowSaturation = 0.78;  // Reduced colour purity.
float rainbowBrightness = 0.22;  // Reduced light output.

// ---------------- Physical Geometry ----------------

float violetAngle = 40.0;
float redAngle = 42.0;
float angularSoftness = 2.0;

float maxSunElevation = 42.0;
float sunElevationFade = 2.3;

float horizonCutoff = 0.0;
float horizonSoftness = 0.1;

// ---------------- Weather ----------------

bool requireWetWeather = true;

// More responsive to weak sunlight, allowing rainbows with subtle sun glare.
float minSunVisibility = 0.005;
float fullSunVisibility = 0.22;

// ---------------- Occlusion ----------------

bool rainbowSkyOnly = true;
float cloudContrast = 0.35;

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

// ---------------- constants ----------------

static const float PI = 3.14159265358979323846;
static const float RAD2DEG = 180.0 / PI;

// ---------------- noise helpers ----------------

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

// ---------------- rainbow helpers ----------------

float bell(float x, float centre, float width) {
    float d = (x - centre) / max(width, 0.0001);
    return exp(-d * d);
}

float3 spectrum(float t, float localSaturation) {
    float3 colour = 0;

    colour += float3(0.48, 0.08, 0.95) * bell(t, 0.03, 0.145);
    colour += float3(0.10, 0.22, 1.00) * bell(t, 0.19, 0.150);
    colour += float3(0.00, 0.72, 1.00) * bell(t, 0.35, 0.150);
    colour += float3(0.06, 1.00, 0.20) * bell(t, 0.51, 0.150);
    colour += float3(1.00, 0.94, 0.04) * bell(t, 0.67, 0.145);
    colour += float3(1.00, 0.39, 0.015) * bell(t, 0.83, 0.145);
    colour += float3(1.00, 0.035, 0.015) * bell(t, 0.98, 0.145);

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

// ---------------- main pass ----------------

float4 rainbowPS(float2 tex : TEXCOORD0, float2 vpos : VPOS) : COLOR0
{
    float4 scene = tex2D(s0, tex);

    if (isInterior || isUnderwater) {
        return scene;
    }

    float depth = sample0(s2, tex).r;
    float3 dir = toWorld(tex);
    float3 dirN = normalize(dir);

    // sunpos is already the direction toward the sun.
    float3 sunDir = (dot(sunpos, sunpos) > 0.0001) ? normalize(sunpos) : float3(0, 0, 1);
    float3 antisolarDir = -sunDir;

    float angularDistance = acos(clamp(dot(dirN, antisolarDir), -1.0, 1.0)) * RAD2DEG;
    float viewElevation = asin(clamp(dirN.z, -1.0, 1.0)) * RAD2DEG;
    float sunElevation = asin(clamp(sunDir.z, -1.0, 1.0)) * RAD2DEG;

    float primaryInner = min(violetAngle, redAngle - 0.01);
    float primaryOuter = max(redAngle, primaryInner + 0.01);
    float primaryT = saturate((angularDistance - primaryInner) / (primaryOuter - primaryInner));
    float primaryAlpha = angularBand(angularDistance, primaryInner, primaryOuter, angularSoftness);

    float horizonMask = smoothstep(
        horizonCutoff - horizonSoftness,
        horizonCutoff + horizonSoftness,
        viewElevation
    );

    float sunriseMask = smoothstep(-1.0, 1.5, sunElevation);
    float highSunMask = 1.0 - smoothstep(
        maxSunElevation - sunElevationFade,
        maxSunElevation,
        sunElevation
    );
    float solarGeometryMask = sunriseMask * highSunMask;

    float weatherMask = requireWetWeather ? saturate(rainDroplets) : 1.0;

    // MGE XE sunvis is the available sunlight-visibility signal.
    // Lower thresholds retain a subdued bow under weak sunlight.
    float directSunMask = smoothstep(
        minSunVisibility,
        max(fullSunVisibility, minSunVisibility + 0.001),
        sunvis
    );

    float environmentMask = solarGeometryMask * weatherMask * directSunMask;

    if (rainbowTestMode) {
        environmentMask = 1.0;
    }

    float depthMask = 1.0;
    if (rainbowSkyOnly) {
        depthMask = smoothstep(SKY_DEPTH_LOW, SKY_DEPTH_HIGH, depth);
    }

    float atmosphericMask = 1.0;
    if (breakupEnabled) {
        float azimuth = atan2(dirN.y, dirN.x) / (2.0 * PI);
        float2 noisePos = float2(azimuth * breakupScale, dirN.z * breakupScale * 0.80);
        noisePos.x += time * breakupSpeed * (0.000008 + rainWindSpeed * 0.000002);

        float n = fbm2(noisePos);
        float patchy = 0.30 + 0.70 * smoothstep(0.22, 0.82, n);
        atmosphericMask = lerp(1.0, patchy, breakupAmount);
    }

    float luminance = dot(max(scene.rgb, 0.0), float3(0.2126, 0.7152, 0.0722));
    float contrastBoost = lerp(1.0, lerp(1.34, 0.66, smoothstep(0.18, 0.92, luminance)), cloudContrast);

    // Fog washes out colour and reduces the visibility of the arc.
    float fogFactor = saturate(rainFogginess);
    float localSaturation = lerp(rainbowSaturation, 0.42, fogFactor);
    float fogVisibility = lerp(1.0, 0.68, fogFactor);
    float fogColourBlend = fogFactor * 0.16;

    float commonMask = environmentMask
                     * depthMask
                     * atmosphericMask
                     * contrastBoost
                     * fogVisibility;

    primaryAlpha *= rainbowIntensity * commonMask;

    float secondaryAlpha = 0.0;
    float secondaryT = 0.0;
    float secondaryInner = min(secondaryRedAngle, secondaryVioletAngle - 0.01);
    float secondaryOuter = max(secondaryVioletAngle, secondaryInner + 0.01);

    if (secondaryEnabled) {
        secondaryT = saturate((angularDistance - secondaryInner) / (secondaryOuter - secondaryInner));
        secondaryAlpha = angularBand(angularDistance, secondaryInner, secondaryOuter, angularSoftness * 1.25);
        secondaryAlpha *= rainbowIntensity * secondaryStrength * commonMask;
    }

    if (secondaryEnabled && darkBandEnabled) {
        float darkStart = primaryOuter + angularSoftness * 1.5;
        float darkEnd = secondaryInner - angularSoftness * 1.5;
        float darkBand = smoothstep(darkStart, darkStart + 1.0, angularDistance)
                        * (1.0 - smoothstep(darkEnd - 1.0, darkEnd, angularDistance));

        darkBand *= commonMask * darkBandStrength;
        scene.rgb *= 1.0 - saturate(darkBand);
    }

    float3 primaryColour = spectrum(primaryT, localSaturation);
    float3 secondaryColour = spectrum(1.0 - secondaryT, localSaturation * 0.85);

    float primaryGlow = exp(-pow((primaryT - 0.5) / 0.72, 2.0));
    float secondaryGlow = exp(-pow((secondaryT - 0.5) / 0.72, 2.0));

    primaryColour = lerp(primaryColour, float3(1.0, 1.0, 1.0), primaryGlow * 0.035);
    secondaryColour = lerp(secondaryColour, float3(1.0, 1.0, 1.0), secondaryGlow * 0.025);

    // Slightly pull the rainbow colours toward the sampled sky/scene colour in fog.
    primaryColour = lerp(primaryColour, scene.rgb, fogColourBlend);
    secondaryColour = lerp(secondaryColour, scene.rgb, fogColourBlend);

    float3 rainbowLight = primaryColour * primaryAlpha
                        + secondaryColour * secondaryAlpha;

    float3 baseLdr = saturate(scene.rgb);
    float3 hdrExcess = max(scene.rgb - 1.0, 0.0);
    float3 screened = 1.0 - (1.0 - baseLdr) * (1.0 - saturate(rainbowLight));

    scene.rgb = screened + hdrExcess;
    return scene;
}

technique T0 < string MGEinterface = "MGE XE 0"; string category = "atmosphere"; >
{
    pass { PixelShader = compile ps_3_0 rainbowPS(); }
}
