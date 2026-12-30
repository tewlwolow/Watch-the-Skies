int mgeflags = 9;

// ============================================================
// tew_auroras.fx
// MGE XE / G7 fork
//
// Ray-marched auroral curtains
//
//   - Three folded curtains hanging in a high flat layer, so
//     perspective makes the rays lean toward the zenith
//   - Sharp bright lower border, long soft fade upward
//   - Vertical rays that shimmer and drift along each curtain
//   - Alien touches (scaled by auroraWeirdness): braided twist,
//     pulses crawling upward, thin "roots" below the border
//   - Green -> cyan -> blue -> violet with a pink lower fringe
//
// Some older uniforms are no longer read. They stay declared
// so Lua scripts that set them keep working.
// ============================================================

// ------------------------------------------------------------
// MGE XE uniforms
// ------------------------------------------------------------

float3 eyepos, eyevec;
float4x4 mview;
float4x4 mproj;
float3 sunpos;
float sunvis;
float time;
bool isInterior;
bool isUnderwater;

float auroraVisibility = 1.0;

// Also driven from Lua. The defaults give the full display.
float auroraAmount = 1.0;     // 0 = one far arc, 1 = all curtains
float auroraRedShift = 0.0;   // red upper glow of distant aurora
float auroraPhase = 0.0;      // extra animation time
float auroraPaletteIndex = 0.0; // 0 to 9, see selectPalette

// Shape of tonight's display, set from Lua.
float auroraForm = 1.0;   // 0 to 5, see selectShape
float auroraSeed = 0.0;   // 0 to 999
float auroraNextForm = 1.0;  // form being blended towards
float auroraFormMix = 0.0;   // 0 = auroraForm, 1 = auroraNextForm
float auroraSurge = 0.0;     // 0 to 1 during an outburst


texture lastshader;
texture depthframe;

// ------------------------------------------------------------
// Samplers
// ------------------------------------------------------------

sampler s0 = sampler_state
{
    texture = <lastshader>;
    addressu = clamp;
    addressv = clamp;
    magfilter = linear;
    minfilter = linear;
};

sampler s2 = sampler_state
{
    texture = <depthframe>;
    addressu = clamp;
    addressv = clamp;
    magfilter = point;
    minfilter = point;
};

// ------------------------------------------------------------
// General settings
// ------------------------------------------------------------

bool auroraEnabled = true;
bool auroraTestMode = false;
bool auroraSkyOnly = true;
bool auroraNightOnly = true;

float auroraIntensity = 1.0;
float auroraBrightness = 0.88;

float auroraSpeed = 0.035;
float auroraDistortion = 1.0;
float auroraWeirdness = 1.0;

// ------------------------------------------------------------
// Depth settings
// ------------------------------------------------------------

static const float SKY_DEPTH_LOW = 5000000.0;
static const float SKY_DEPTH_HIGH = 10000000.0;

// ------------------------------------------------------------
// Aurora geometry
// ------------------------------------------------------------

float auroraBottom = 17.0;
float auroraTop = 51.0;

float auroraWidth = 0.0;

float curtainFrequency = 5.0;
float filamentFrequency = 100.0;
float filamentStrength = 0.30;

float secondaryLayerStrength = 0.10;
float secondaryLayerSpeed = -0.55;

float curtainGap = 5.0;

// ------------------------------------------------------------
// Colour animation
// ------------------------------------------------------------

float colourRotationSpeed = 0.0;
float globalColourPulse = 0.0;

float colourSwirlStrength = 0.0;
float colourVariation = 0.10;

float brightnessPulseSpeed = 0.16;
float brightnessPulseStrength = 0.07;

// ------------------------------------------------------------
// Segmentation and opacity
// ------------------------------------------------------------

float auroraPatchScale = 3.5;
float auroraPatchContrast = 1.05;

float auroraFadeSpeed = 0.003;
float auroraFadeStrength = 0.55;

float auroraSwirlSpeed = 0.004;
float auroraSwirlStrength = 1.5;

float auroraCurtainSeparation = 1.0;
float auroraCurtainVariation = 0.75;

float auroraGapStrength = 0.35;
float auroraGapScale = 4.5;

// ------------------------------------------------------------
// Night and twilight
// ------------------------------------------------------------

float fullNightElevation = -10.0;
float twilightElevation = 0.0;

// ------------------------------------------------------------
// Horizon fading
// ------------------------------------------------------------

float horizonStart = 5.0;
float horizonEnd = 13.0;

// ------------------------------------------------------------
// Natural aurora palette
// ------------------------------------------------------------

float3 auroraPrimary =
    float3(0.025, 0.82, 0.27);

float3 auroraSecondary =
    float3(0.015, 0.42, 0.24);

float3 auroraGreen =
    float3(0.025, 0.95, 0.30);

float3 auroraCyan =
    float3(0.12, 0.65, 0.62);

float3 auroraBlue =
    float3(0.08, 0.24, 0.55);

float3 auroraViolet =
    float3(0.30, 0.12, 0.48);

float3 auroraPink =
    float3(0.50, 0.12, 0.24);

float3 auroraUltraviolet =
    float3(0.22, 0.08, 0.40);

float3 auroraAcid =
    float3(0.30, 0.72, 0.12);

// ------------------------------------------------------------
// Constants
// ------------------------------------------------------------

static const float PI = 3.14159265358979323846;
static const float RAD2DEG = 180.0 / PI;

// ------------------------------------------------------------
// Screen sampling
// ------------------------------------------------------------

float4 sample0(sampler2D s, float2 t)
{
    return tex2Dlod(s, float4(t, 0.0, 0.0));
}

// ------------------------------------------------------------
// World-space view reconstruction
// ------------------------------------------------------------

float3 toWorld(float2 tex)
{
    float3 v = float3(
        mview[0][2],
        mview[1][2],
        mview[2][2]);

    v += (1.0 / mproj[0][0] *
        (2.0 * tex.x - 1.0)).xxx *
        float3(
            mview[0][0],
            mview[1][0],
            mview[2][0]);

    v += (-1.0 / mproj[1][1] *
        (2.0 * tex.y - 1.0)).xxx *
        float3(
            mview[0][1],
            mview[1][1],
            mview[2][1]);

    return v;
}

// ------------------------------------------------------------
// Ray march settings
// ------------------------------------------------------------

// Lower this (40, 32) if the frame rate drops.
#define AURORA_STEPS 48

float auroraExposure = 9.0;

// Per-pixel shift of the samples, 0 = off, 1 = a full step.
// Hides slice bands. Lower it if the sky looks grainy.
float sampleJitter = 0.8;
static float rayOffset = 0.5;
float curtainThickness = 0.085;

// ------------------------------------------------------------
// Noise
// ------------------------------------------------------------

float hash11(float p)
{
    p = frac(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return frac(p);
}

float noise1D(float x)
{
    float i = floor(x);
    float f = frac(x);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(hash11(i), hash11(i + 1.0), f);
}

// Same noise, also returning its slope in y.
float2 noiseSlope(float x)
{
    float i = floor(x);
    float f = frac(x);
    float a = hash11(i);
    float b = hash11(i + 1.0);
    return float2(lerp(a, b, f * f * (3.0 - 2.0 * f)),
        (b - a) * 6.0 * f * (1.0 - f));
}

// ------------------------------------------------------------
// RGB hue rotation
// ------------------------------------------------------------
float3 rotateHue(float3 c, float angle)
{
    float s = sin(angle);
    float co = cos(angle);

    float3 result;

    result.r =
        (0.299 + 0.701 * co + 0.168 * s) * c.r +
        (0.587 - 0.587 * co + 0.330 * s) * c.g +
        (0.114 - 0.114 * co - 0.497 * s) * c.b;

    result.g =
        (0.299 - 0.299 * co - 0.328 * s) * c.r +
        (0.587 + 0.413 * co + 0.035 * s) * c.g +
        (0.114 - 0.114 * co + 0.292 * s) * c.b;

    result.b =
        (0.299 - 0.300 * co + 1.250 * s) * c.r +
        (0.587 - 0.588 * co - 1.050 * s) * c.g +
        (0.114 + 0.886 * co - 0.203 * s) * c.b;

    return saturate(result);
}

// ------------------------------------------------------------
// Colour by height on the curtain (0 = lower border, 1 = top)
// ------------------------------------------------------------

static float3 palLower, palMiddle, palUpper, palTop, palFringe;

void selectPalette()
{
    if(auroraPaletteIndex < 0.5) // Classic, uses the colours above
    {
        palLower  = auroraGreen;
        palMiddle = auroraCyan;
        palUpper  = auroraBlue;
        palTop    = auroraViolet * 1.35;
        palFringe = auroraPink * 1.7;
    }
    else if(auroraPaletteIndex < 1.5) // Gong bronze
    {
        palLower  = float3(1.00, 0.66, 0.08);
        palMiddle = float3(0.80, 0.38, 0.04);
        palUpper  = float3(0.08, 0.55, 0.40);
        palTop    = float3(0.05, 0.22, 0.40);
        palFringe = float3(0.90, 0.14, 0.04);
    }
    else if(auroraPaletteIndex < 2.5) // Red Mountain
    {
        palLower  = float3(1.00, 0.30, 0.03);
        palMiddle = float3(0.85, 0.07, 0.08);
        palUpper  = float3(0.48, 0.03, 0.26);
        palTop    = float3(0.24, 0.05, 0.42);
        palFringe = float3(1.00, 0.72, 0.14);
    }
    else if(auroraPaletteIndex < 3.5) // Frangipani
    {
        palLower  = float3(1.00, 0.32, 0.50);
        palMiddle = float3(0.85, 0.16, 0.68);
        palUpper  = float3(0.45, 0.14, 0.80);
        palTop    = float3(0.12, 0.22, 0.72);
        palFringe = float3(1.00, 0.76, 0.28);
    }
    else if(auroraPaletteIndex < 4.5) // Sea of Ghosts
    {
        palLower  = float3(0.42, 0.88, 0.90);
        palMiddle = float3(0.12, 0.55, 0.90);
        palUpper  = float3(0.08, 0.20, 0.75);
        palTop    = float3(0.34, 0.10, 0.65);
        palFringe = float3(0.80, 0.95, 0.85);
    }
    else if(auroraPaletteIndex < 5.5) // Bitter Coast
    {
        palLower  = float3(0.55, 0.95, 0.04);
        palMiddle = float3(0.03, 0.82, 0.45);
        palUpper  = float3(0.02, 0.42, 0.55);
        palTop    = float3(0.40, 0.05, 0.60);
        palFringe = float3(0.98, 0.12, 0.78);
    }
    else if(auroraPaletteIndex < 6.5) // Five tones
    {
        palLower  = float3(0.05, 0.85, 0.38);
        palMiddle = float3(0.03, 0.70, 0.80);
        palUpper  = float3(0.22, 0.14, 0.85);
        palTop    = float3(0.80, 0.08, 0.45);
        palFringe = float3(1.00, 0.62, 0.05);
    }
    else if(auroraPaletteIndex < 7.5) // Telvanni spores
    {
        palLower  = float3(0.62, 0.42, 0.95);
        palMiddle = float3(0.95, 0.35, 0.62);
        palUpper  = float3(0.90, 0.55, 0.12);
        palTop    = float3(0.05, 0.50, 0.48);
        palFringe = float3(0.55, 0.95, 0.75);
    }
    else if(auroraPaletteIndex < 8.5) // Daedric shrine
    {
        palLower  = float3(0.85, 0.03, 0.42);
        palMiddle = float3(0.55, 0.02, 0.18);
        palUpper  = float3(0.20, 0.02, 0.45);
        palTop    = float3(0.04, 0.10, 0.42);
        palFringe = float3(0.45, 1.00, 0.10);
    }
    else // Strider dusk
    {
        palLower  = float3(0.98, 0.72, 0.32);
        palMiddle = float3(0.95, 0.30, 0.25);
        palUpper  = float3(0.10, 0.55, 0.62);
        palTop    = float3(0.14, 0.12, 0.55);
        palFringe = float3(1.00, 0.45, 0.62);
    }
}

float3 auroraRamp(float u)
{
    float3 c = lerp(palLower, palMiddle, smoothstep(0.12, 0.38, u));
    c = lerp(c, palUpper, smoothstep(0.34, 0.60, u));
    c = lerp(c, palTop, smoothstep(0.52, 0.85, u));

    // Pink fringe along the lower border.
    return lerp(c, palFringe, 1.0 - smoothstep(0.02, 0.13, u));
}

// ------------------------------------------------------------
// Shape of the display
// ------------------------------------------------------------

static float4 shapeA; // fold, bow, thickness, rays
static float4 shapeB; // gaps, ray falloff, main offset, swirl
static float4 shapeC; // heading cos, heading sin, noise shift, swirl x
static float2 shapeFar; // second curtain distance, strength

// farther: distance and strength of the second curtain.
void formShape(float form, out float4 a, out float4 b, out float2 farther)
{
    if(form < 0.5)          // Quiet arc: smooth, bowed, soft
    {
        a = float4(0.30, 0.16, 1.60, 0.30);
        b = float4(0.10, 1.50, 1.00, 0.0);
        farther = float2(1.9, 1.0);
    }
    else if(form < 1.5)     // Drapery: the original look
    {
        a = float4(1.00, 0.02, 1.00, 1.00);
        b = float4(1.00, 1.00, 1.00, 0.0);
        farther = float2(1.9, 1.0);
    }
    else if(form < 2.5)     // Great swirl
    {
        a = float4(0.45, 0.00, 1.10, 0.90);
        b = float4(0.40, 1.00, 1.00, 3.2);
        farther = float2(1.9, 1.0);
    }
    else if(form < 3.5)     // Broken pillars: tall, separate rays
    {
        a = float4(0.60, 0.04, 1.40, 1.30);
        b = float4(1.25, 0.50, 1.00, 0.0);
        farther = float2(1.9, 1.0);
    }
    else if(form < 4.5)     // Twin bands: thin, close together
    {
        a = float4(0.65, 0.09, 0.65, 0.70);
        b = float4(0.35, 1.35, 1.00, 0.0);
        farther = float2(1.35, 1.6);
    }
    else                    // Crown: folds almost overhead
    {
        a = float4(1.50, 0.00, 1.10, 1.15);
        b = float4(0.80, 0.75, 0.30, 0.0);
        farther = float2(1.9, 1.0);
    }
}

void selectShape()
{
    float4 a0, b0, a1, b1;
    float2 f0, f1;
    formShape(auroraForm, a0, b0, f0);
    formShape(auroraNextForm, a1, b1, f1);

    float blend = saturate(auroraFormMix);
    shapeA = lerp(a0, a1, blend);
    shapeB = lerp(b0, b1, blend);
    shapeFar = lerp(f0, f1, blend);

    // Outbursts: deeper folds, sharper and longer rays.
    float surge = saturate(auroraSurge);
    shapeA.x *= 1.0 + 0.55 * surge;
    shapeA.w += 0.35 * surge;
    shapeB.y *= 1.0 - 0.45 * surge;

    float k = auroraSeed + 1.0;

    // Nightly jitter, so two nights of one form still differ.
    shapeA.x *= lerp(0.75, 1.30, hash11(k * 3.1));
    shapeA.y *= hash11(k * 5.7) < 0.5 ? -1.0 : 1.0;
    shapeB.w *= hash11(k * 7.9) < 0.5 ? -1.0 : 1.0;

    // Heading: up to about 40 degrees either side of east-west.
    float heading = (hash11(k * 11.3) - 0.5) * 1.4;
    shapeC = float4(cos(heading), sin(heading),
        auroraSeed * 0.373, (hash11(k * 13.7) - 0.5) * 2.0);
}

float2 turn(float2 v, float c, float s)
{
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// ------------------------------------------------------------
// One curtain, sampled at one point of the view ray
//
// p        horizontal position in the aurora layer
// u        normalised height
// offset   north (+) or south (-) offset of the curtain
// ------------------------------------------------------------

float3 sampleCurtain(
    float2 p,
    float u,
    float offset,
    float seed,
    float t,
    float2 stepSize)
{
    float x = p.x + seed * 7.3 + shapeC.z;
    float thickness = curtainThickness * shapeA.z;
    float distortion = auroraDistortion * shapeA.x;
    float fs = curtainFrequency / 5.0;

    // Large folds, smaller folds, fine ripples.
    float2 n1 = noiseSlope(x * 0.55 * fs + t * 0.35 + seed);
    float2 n2 = noiseSlope(x * 1.60 * fs - t * 0.60 + seed * 3.0);
    float2 n3 = noiseSlope(x * 4.50 + t * 1.10);

    float amp1 = 1.5 * distortion;
    float amp2 = 0.55 * distortion;
    float amp3 = 0.11 * saturate(2.0 - abs(stepSize.x) * 4.5 * 6.0);

    float fold = (n1.x - 0.5) * amp1 +
        (n2.x - 0.5) * amp2 +
        (n3.x - 0.5) * amp3;

    // How steeply the folds run at this point.
    float foldSlope = n1.y * amp1 * 0.55 * fs +
        n2.y * amp2 * 1.60 * fs +
        n3.y * amp3 * 4.50;

    // The sheet braids around itself as it rises.
    float twist = auroraWeirdness * 0.07 *
        sin(x * 5.0 + u * 6.0 - t * 5.0 + seed);

    // Bend the whole curtain into an arc.
    float bow = shapeA.y * min(p.x * p.x, 16.0);

    float d = p.y - offset - fold - twist + bow;
    // Never thinner than the gap between ray march samples,
    // otherwise the samples show up as bands or grain.
    // Distance to the sheet covered by one step, including the
    // slope of the folds and the bow.
    float bowSlope = p.x * p.x < 16.0 ? 2.0 * shapeA.y * p.x : 0.0;
    float across = stepSize.y + (bowSlope - foldSlope) * stepSize.x;

    float w = sqrt(thickness * thickness +
        1.6 * max(dot(stepSize, stepSize), across * across));

    float3 result = float3(0.0, 0.0, 0.0);

    // Only do the detail work close to the sheet.
    [branch]
    if(abs(d) < w * 10.0)
    {
        float sheet = (thickness / w) *
            (exp(-d * d / (w * w)) +
             0.10 * exp(-d * d / (w * w * 14.0)));

        float rx = x + twist * 0.3;

        // Fade out ray detail too fine for the samples to resolve.
        float coarse = saturate(2.0 - abs(stepSize.x) * 9.0 * 3.0);
        float fine = saturate(2.0 - abs(stepSize.x) * 23.0 * 3.0);

        float rays = 0.5 +
            (noise1D(rx * 9.0 + t * 1.5) - 0.5) * 0.65 * coarse +
            (noise1D(rx * 23.0 - t * 2.5) - 0.5) * 0.35 * fine;

        rays = smoothstep(0.25, 0.80, rays);
        // Smooth forms also get an even upper edge.
        rays = lerp(0.5, rays, saturate(shapeA.w));

        // Ragged lower border.
        float uu = u - (noise1D(x * 2.2 - t) - 0.5) * 0.14 *
            saturate(2.0 - abs(stepSize.x) * 2.2 * 6.0);

        // Bright rays reach higher than dim ones.
        float vertical =
            smoothstep(0.0, 0.07, uu) *
            exp(-max(uu, 0.0) * lerp(4.5, 1.5, rays) * shapeB.y);

        float rayAmount = saturate(filamentStrength * 2.8 * shapeA.w);
        float brightness = lerp(1.0, 0.15 + 1.7 * rays, rayAmount);

        // Bright stretches and near-empty gaps along the curtain.
        float patches = max(0.0, lerp(1.0, 0.20 + 1.05 *
            smoothstep(0.28, 0.72,
                noise1D(x * 0.8 - t * 0.8 + seed * 11.0)), shapeB.x));

        // Pulses that crawl upward.
        float crawl = 1.0 + auroraWeirdness * 0.8 *
            smoothstep(0.65, 1.0,
                sin(uu * 11.0 - t * 14.0 + noise1D(x * 1.3) * 12.0)) *
            saturate(2.0 - abs(stepSize.x) * 30.0);

        // Thin tendrils dangling below the border.
        float roots = auroraWeirdness *
            saturate(2.0 - abs(stepSize.x) * 14.0 * 3.0) *
            smoothstep(0.70, 0.90, noise1D(x * 14.0 + t * 2.0)) *
            smoothstep(-0.22, 0.0, uu) *
            (1.0 - smoothstep(0.0, 0.07, uu));

        result =
            (lerp(auroraRamp(saturate(uu)), float3(0.95, 0.09, 0.12),
                 auroraRedShift * smoothstep(0.05, 0.45, uu)) * vertical * brightness * crawl +
             palTop * roots * 0.7) *
            sheet * patches;
    }

    return result;
}

// ------------------------------------------------------------
// March through the aurora layer
// ------------------------------------------------------------

float3 calculateAurora(float3 dir)
{
    float t = time * auroraSpeed + auroraPhase;
    float t2 = t * secondaryLayerSpeed;

    // auroraBottom / auroraTop still set where the main curtain
    // sits in the sky (degrees of elevation).
    float mainDistance = 1.0 / tan(radians(clamp(auroraBottom + 12.0, 10.0, 70.0)));
    float topHeight = max(1.3,
        mainDistance * tan(radians(clamp(auroraTop, 20.0, 75.0))));

    float backStrength = secondaryLayerStrength * 5.0;
    // Curtains appear one by one as the amount rises.
    float farStrength = backStrength * lerp(1.6, 1.0, auroraAmount);
    float mainStrength = lerp(0.22, 1.0, smoothstep(0.15, 0.65, auroraAmount));
    float southStrength = backStrength * 0.6 *
        smoothstep(0.60, 0.95, auroraAmount);

    // Turning the view ray turns the whole display.
    float2 slope = turn(dir.xy / max(dir.z, 0.06), shapeC.x, shapeC.y);

    // Distant aurora never comes overhead.
    float mainOffset = mainDistance * lerp(1.0, shapeB.z, auroraAmount);

    // Twin bands pull the far curtain in close to the main one.
    float farOffset = mainDistance * shapeFar.x;
    farStrength *= shapeFar.y;

    float2 swirlCentre = float2(shapeC.w, mainOffset);

    float du = 1.32 / AURORA_STEPS;
    // Horizontal distance covered by one sample step.
    float2 stepSize = slope * (topHeight - 1.0) * du;

    float3 sum = float3(0.0, 0.0, 0.0);

    [loop]
    for(int i = 0; i < AURORA_STEPS; i++)
    {
        float u = -0.22 + (i + rayOffset) * du;
        float2 p = slope * (1.0 + u * (topHeight - 1.0));

        float2 mp = p;
        float2 ms = stepSize;

        // Wind the main curtain into a spiral around one point.
        [branch]
        if(shapeB.w != 0.0)
        {
            float2 r = p - swirlCentre;
            float a = shapeB.w * exp(-dot(r, r) * 0.8);
            float ca = cos(a);
            float sa = sin(a);
            mp = swirlCentre + turn(r, ca, sa);
            ms = turn(stepSize, ca, sa) * (1.0 + abs(a) * 0.5);
        }

        float3 c = sampleCurtain(mp, u, mainOffset, 0.0, t, ms) * mainStrength;

        // Far curtain, low in the north.
        c += sampleCurtain(p, u, farOffset, 4.0, t2, stepSize) * farStrength;

        // Faint curtain past the zenith, to the south.
        [branch]
        if(southStrength > 0.0)
        {
            c += sampleCurtain(p, u, -0.55, 9.0, t2, stepSize) * southStrength;
        }

        // Fade with distance.
        sum += c * exp(-max(length(p) - 3.0, 0.0) * 0.28);
    }

    return sum * du;
}

// ------------------------------------------------------------
// Sky depth visibility
// ------------------------------------------------------------

float calculateDepthVisibility(float depth)
{
    return smoothstep(
        SKY_DEPTH_LOW,
        SKY_DEPTH_HIGH,
        depth);
}

// ------------------------------------------------------------
// Solar twilight visibility
// ------------------------------------------------------------

float calculateSolarVisibility(float3 sunDirection)
{
    float sunElevation = asin(
        clamp(sunDirection.z, -1.0, 1.0)) * RAD2DEG;

    return 1.0 - smoothstep(
        fullNightElevation,
        twilightElevation,
        sunElevation);
}

// ------------------------------------------------------------
// Main post-processing pixel shader
// ------------------------------------------------------------

float4 auroraPS(
    float2 tex : TEXCOORD0,
    float2 vpos : VPOS) : COLOR0
{
    float4 scene = sample0(s0, tex);

    if(!auroraEnabled ||
       isInterior ||
       isUnderwater)
    {
        return scene;
    }

    // Sky depth masking.
    float depth = sample0(s2, tex).r;

    float depthMask = 1.0;

    if(auroraSkyOnly)
    {
        depthMask = calculateDepthVisibility(depth);
    }

    // World-space viewing direction.
    float3 direction = normalize(toWorld(tex));

    float elevation = asin(
        clamp(direction.z, -1.0, 1.0)) * RAD2DEG;

    // Solar geometry and twilight.
    float sunLength = dot(sunpos, sunpos);

    float validSun = step(
        0.0001,
        sunLength);

    float3 sunDir = (sunLength > 0.0001)
        ? normalize(sunpos)
        : float3(0, 0, 1);

    float solarMask = 1.0;

    if(auroraNightOnly)
    {
        solarMask = calculateSolarVisibility(sunDir);
        solarMask *= validSun;
    }

    // Test mode bypasses solar and depth restrictions.
    if(auroraTestMode)
    {
        solarMask = 1.0;
        depthMask = 1.0;
    }

    // Lua weather opacity.
    float weatherMask = saturate(auroraVisibility);

    // Horizon fade.
    float horizonMask = smoothstep(
        horizonStart,
        horizonEnd,
        elevation);

    float mask =
        depthMask *
        solarMask *
        weatherMask *
        horizonMask;

    // Skip the expensive part where nothing would show.
    [branch]
    if(mask <= 0.001)
    {
        return scene;
    }

    selectPalette();
    selectShape();

    rayOffset = 0.5 + (frac(52.9829189 *
        frac(dot(vpos, float2(0.06711056, 0.00583715)))) - 0.5) * sampleJitter;

    float3 aurora = calculateAurora(direction);

    float pulse = 1.0 +
        brightnessPulseStrength *
        sin(time * brightnessPulseSpeed);

    // Soft exposure curve keeps bright folds from clipping.
    aurora = 1.0 - exp(-aurora * auroraExposure *
        auroraIntensity * auroraBrightness * pulse);

    aurora = rotateHue(aurora, colourRotationSpeed * time);

    // Screen blend.
    scene.rgb += aurora * mask * (1.0 - saturate(scene.rgb));

    // Deband: about one 8-bit step of fine noise, applied after
    // blending so smooth gradients don't quantise into stripes.
    float grain1 = frac(52.9829189 *
        frac(dot(vpos, float2(0.06711056, 0.00583715))));
    float grain2 = frac(52.9829189 *
        frac(dot(vpos + 47.0, float2(0.00583715, 0.06711056))));

    scene.rgb += (grain1 + grain2 - 1.0) / 255.0 *
        saturate(mask * 20.0);

    return scene;
}

// ------------------------------------------------------------
// MGE XE technique registration
// ------------------------------------------------------------

technique T0 <
    string MGEinterface = "MGE XE 0";
    string category = "atmosphere";
>
{
    pass
    {
        PixelShader = compile ps_3_0 auroraPS();
    }
}
