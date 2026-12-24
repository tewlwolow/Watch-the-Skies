int mgeflags = 9;

// ============================================================
// tew_auroras.fx
// MGE XE / G7 fork
//
// Procedural segmented aurora post-processing shader.
//
// Features:
//   - Three separated aurora curtains
//   - Independent localized opacity fields
//   - Complete localized fading to zero opacity
//   - Slow opacity and swirl animation
//   - Vertical filaments and secondary ribbons
//   - Counter-moving secondary aurora
//   - Duotone colour transitions
//   - Rainbow-compatible sky depth masking
//   - Continuous solar-elevation twilight fading
//   - Lua-controlled weather opacity
//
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

// From Lua: weather-dependent aurora opacity.
float auroraVisibility = 1.0;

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

float auroraIntensity = 0.95;
float auroraBrightness = 0.78;

float auroraSpeed = 0.055;
float auroraDistortion = 1.0;
float auroraWeirdness = 1.5;

// ------------------------------------------------------------
// Depth settings
// ------------------------------------------------------------

static const float SKY_DEPTH_LOW = 5000000.0;
static const float SKY_DEPTH_HIGH = 10000000.0;

// ------------------------------------------------------------
// Aurora geometry
// ------------------------------------------------------------

float auroraBottom = 18.0;
float auroraTop = 48.0;

float auroraWidth = 0.0;

float curtainFrequency = 13.0;
float filamentFrequency = 125.0;
float filamentStrength = 0.65;

float secondaryLayerStrength = 0.45;
float secondaryLayerSpeed = -0.65;

// ------------------------------------------------------------
// Colour animation
// ------------------------------------------------------------

float colourRotationSpeed = 0.55;
float globalColourPulse = 0.85;

float colourSwirlStrength = 0.45;
float colourVariation = 0.65;

float brightnessPulseSpeed = 0.65;
float brightnessPulseStrength = 0.12;

// ------------------------------------------------------------
// Segmentation and independent opacity
// ------------------------------------------------------------

float auroraPatchScale = 3.5;
float auroraPatchContrast = 1.35;

float auroraFadeSpeed = 0.003;
float auroraFadeStrength = 1.0;

float auroraSwirlSpeed = 0.004;
float auroraSwirlStrength = 2.2;

float auroraCurtainSeparation = 1.0;
float auroraCurtainVariation = 0.75;

float auroraGapStrength = 0.68;
float auroraGapScale = 5.0;

// ------------------------------------------------------------
// Night and twilight
// ------------------------------------------------------------

// Full aurora strength at or below this solar elevation.
float fullNightElevation = -10.0;

// Aurora fades out as the sun approaches this elevation.
float twilightElevation = 0.0;

// ------------------------------------------------------------
// Horizon fading
// ------------------------------------------------------------

float horizonStart = 5.0;
float horizonEnd = 13.0;

// ------------------------------------------------------------
// Duotone palette
// ------------------------------------------------------------

float3 auroraPrimary =
    float3(0.10, 0.85, 1.0);

float3 auroraSecondary =
    float3(0.65, 0.08, 1.0);

float3 auroraGreen =
    float3(0.06, 1.0, 0.12);

float3 auroraCyan =
    float3(0.0, 0.85, 1.0);

float3 auroraBlue =
    float3(0.05, 0.18, 1.0);

float3 auroraViolet =
    float3(0.58, 0.035, 1.0);

float3 auroraPink =
    float3(1.0, 0.025, 0.38);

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
// Procedural noise
// ------------------------------------------------------------

float hash31(float3 p)
{
    p = frac(p * 0.1031);
    p += dot(p, p.yzx + 33.33);

    return frac((p.x + p.y) * p.z);
}

float noise3D(float3 p)
{
    float3 i = floor(p);
    float3 f = frac(p);

    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash31(i);
    float n100 = hash31(i + float3(1,0,0));
    float n010 = hash31(i + float3(0,1,0));
    float n110 = hash31(i + float3(1,1,0));

    float n001 = hash31(i + float3(0,0,1));
    float n101 = hash31(i + float3(1,0,1));
    float n011 = hash31(i + float3(0,1,1));
    float n111 = hash31(i + float3(1,1,1));

    float z0 = lerp(
        lerp(n000, n100, f.x),
        lerp(n010, n110, f.x),
        f.y);

    float z1 = lerp(
        lerp(n001, n101, f.x),
        lerp(n011, n111, f.x),
        f.y);

    return lerp(z0, z1, f.z);
}

// ------------------------------------------------------------
// Fractal Brownian motion
// ------------------------------------------------------------

float fbm3D(float3 p)
{
    float value = 0.0;
    float amplitude = 0.5;

    [unroll]
    for(int i = 0; i < 4; i++)
    {
        value += noise3D(p) * amplitude;

        p = p * 2.03 +
            float3(13.7, 7.1, 19.3);

        amplitude *= 0.5;
    }

    return value;
}

// ------------------------------------------------------------
// Independent aurora opacity field
// ------------------------------------------------------------

float calculateAuroraOpacity(
    float3 direction,
    float azimuth,
    float elevation,
    float t)
{
    float swirl = sin(
        azimuth * 3.0 +
        elevation * 0.045 -
        t * auroraSwirlSpeed);

    float3 p = direction * auroraPatchScale;

    p += float3(
        swirl * auroraSwirlStrength,
        cos(
            elevation * 0.08 +
            t * auroraFadeSpeed * 4.0) *
            auroraSwirlStrength,
        t * auroraFadeSpeed);

    float largeNoise = fbm3D(p);

    float smallNoise = fbm3D(
        p * auroraGapScale +
        float3(12.4, 7.3, 19.1));

    float temporalPulse = fbm3D(
        p * 1.35 +
        float3(
            t * auroraFadeSpeed * 3.5,
            -t * auroraFadeSpeed * 2.2,
            t * auroraFadeSpeed * 1.6));

    float opacityField =
        largeNoise * 0.55 +
        smallNoise * 0.25 +
        temporalPulse * 0.20;

    float opacity = smoothstep(
        lerp(0.20, 0.42, auroraGapStrength),
        lerp(0.65, 0.82, auroraGapStrength),
        opacityField);

    opacity = pow(
        saturate(opacity),
        auroraPatchContrast);

    float localPulse = 0.5 + 0.5 * sin(
        azimuth * 8.0 +
        elevation * 0.11 +
        t * auroraFadeSpeed * 0.15 +
        largeNoise * 8.0);

    localPulse = smoothstep(
        0.15,
        0.85,
        localPulse);

    opacity *= lerp(
        1.0,
        localPulse,
        auroraFadeStrength);

    return saturate(opacity);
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
// Duotone gradient palette
// ------------------------------------------------------------

float3 auroraPalette(float x)
{
    float3 duotone = lerp(
        auroraPrimary,
        auroraSecondary,
        smoothstep(0.05, 0.95, x));

    float3 detail = lerp(
        auroraGreen,
        auroraCyan,
        smoothstep(0.0, 0.28, x));

    detail = lerp(
        detail,
        auroraBlue,
        smoothstep(0.35, 0.58, x));

    detail = lerp(
        detail,
        auroraViolet,
        smoothstep(0.52, 0.78, x));

    detail = lerp(
        detail,
        auroraPink,
        smoothstep(0.78, 1.0, x));

    return lerp(duotone, detail, 0.22);
}

// ------------------------------------------------------------
// Global coordinated colour pulse
// ------------------------------------------------------------

float3 applyGlobalColourPulse(float3 colour)
{
    float t = time * colourRotationSpeed;

    float pulse = sin(t);

    float hue = pulse * globalColourPulse;

    return rotateHue(colour, hue);
}

// ------------------------------------------------------------
// Primary segmented aurora layer
// ------------------------------------------------------------

float3 calculateAurora(float3 direction)
{
    float3 dir = normalize(direction);

    float azimuth = atan2(dir.y, dir.x);

    float elevation = asin(
        clamp(dir.z, -1.0, 1.0)) * RAD2DEG;

    float t = time * auroraSpeed;

    float3 noisePos = dir * 7.0;

    noisePos += float3(
        t * 0.35,
        -t * 0.22,
        t * 0.18);

    float n1 = fbm3D(noisePos);

    float n2 = fbm3D(
        noisePos * 1.8 + 14.0);

    float wave = sin(
        azimuth * curtainFrequency +
        t * 1.7);

    wave *= 4.0;

    wave += sin(
        azimuth * 27.0 -
        t * 0.8) * 1.5;

    wave += sin(
        azimuth * 5.0 +
        t * 0.4) * 5.0;

    wave += (n1 - 0.5) *
        auroraDistortion * 12.0;

    float lower =
        auroraBottom + wave * 0.25;

    float upper =
        auroraTop + wave +
        (n2 - 0.5) * 9.0;

    // Lower curtain.
    float bandLower = smoothstep(
        lower,
        lower + 4.0,
        elevation);

    bandLower *= 1.0 - smoothstep(
        lower + 13.0,
        lower + 19.0,
        elevation);

    // Middle curtain.
    float bandMiddle = smoothstep(
        lower + 9.0,
        lower + 16.0,
        elevation);

    bandMiddle *= 1.0 - smoothstep(
        lower + 25.0,
        lower + 32.0,
        elevation);

    // Upper curtain.
    float bandUpper = smoothstep(
        upper - 19.0,
        upper - 12.0,
        elevation);

    bandUpper *= 1.0 - smoothstep(
        upper - 2.0,
        upper + 4.0,
        elevation);

    float curtainPulse1 = 0.85 +
        0.15 * sin(
            time * 0.35 +
            azimuth * 2.0);

    float curtainPulse2 = 0.85 +
        0.15 * sin(
            time * 0.27 -
            azimuth * 3.0);

    float curtainPulse3 = 0.85 +
        0.15 * sin(
            time * 0.42 +
            azimuth * 4.0);

    float band =
        bandLower * curtainPulse1 +
        bandMiddle * curtainPulse2 * 0.85 +
        bandUpper * curtainPulse3 * 0.65;

    band = saturate(band);

    float fragments = fbm3D(
        dir * 19.0 +
        float3(
            t * 0.7,
            -t * 0.4,
            t * 0.3));

    float fragmentation = smoothstep(
        0.16,
        0.72,
        fragments);

    float strand = sin(
        azimuth * filamentFrequency +
        t * 3.0 +
        n1 * 18.0 +
        elevation * 0.07);

    strand = pow(abs(strand), 10.0);

    float beams = sin(
        azimuth * 43.0 +
        n2 * 15.0 +
        t * 1.2);

    beams = pow(abs(beams), 16.0);

    float detail = 0.38 +
        fragmentation * 0.45 +
        strand * filamentStrength +
        beams * 0.35;

    float density = band * detail;

    float localOpacity = calculateAuroraOpacity(
        dir,
        azimuth,
        elevation,
        time);

    density *= localOpacity;

    density *= lerp(0.55, 1.0, n1);

    float glow = smoothstep(
        lower,
        lower + 18.0,
        elevation);

    glow *= 1.0 - smoothstep(
        upper - 10.0,
        upper + 3.0,
        elevation);

    density += glow * band *
        localOpacity * 0.14;

    float colourPosition =
        n2 * 0.55 +
        n1 * 0.25 +
        sin(azimuth * 4.0 + t) * 0.12 +
        elevation * 0.003;

    float3 colour = auroraPalette(
        saturate(colourPosition));

    float localSwirl = sin(
        azimuth * 3.0 -
        elevation * 0.055 +
        t * 0.7);

    float hueAngle =
        localSwirl * colourSwirlStrength +
        (n1 - 0.5) * colourVariation;

    colour = rotateHue(colour, hueAngle);

    colour = applyGlobalColourPulse(colour);

    colour += auroraViolet *
        beams * auroraWeirdness * 0.12;

    colour += auroraCyan *
        strand * auroraWeirdness * 0.10;

    float pulse = 1.0 +
        brightnessPulseStrength *
        sin(time * brightnessPulseSpeed);

    return colour * density * pulse;
}

// ------------------------------------------------------------
// Secondary counter-moving aurora layer
// ------------------------------------------------------------

float3 calculateSecondaryAurora(float3 direction)
{
    float3 dir = normalize(direction);

    float azimuth = atan2(dir.y, dir.x);

    float elevation = asin(
        clamp(dir.z, -1.0, 1.0)) * RAD2DEG;

    float t = time *
        auroraSpeed *
        secondaryLayerSpeed;

    float n = fbm3D(
        dir * 13.0 +
        float3(t, t * 0.3, -t * 0.5));

    float wave = sin(
        azimuth * 19.0 +
        t * 1.4) * 5.0;

    wave += sin(
        azimuth * 39.0 -
        t) * 2.0;

    wave += (n - 0.5) * 11.0;

    float lower =
        auroraBottom + 8.0 + wave * 0.3;

    float upper =
        auroraTop - 5.0 + wave;

    float band = smoothstep(
        lower,
        lower + 6.0,
        elevation);

    band *= 1.0 - smoothstep(
        upper - 7.0,
        upper,
        elevation);

    float ribbons = sin(
        azimuth * 77.0 +
        t * 2.0 +
        n * 22.0);

    ribbons = pow(abs(ribbons), 9.0);

    float density = band *
        (0.25 + ribbons * 0.65);

    float secondaryOpacity = calculateAuroraOpacity(
        dir,
        azimuth,
        elevation,
        time * 0.75 + 17.0);

    density *= secondaryOpacity;

    float3 colour = lerp(
        auroraViolet,
        auroraCyan,
        n);

    colour = lerp(
        colour,
        auroraPink,
        ribbons * 0.7);

    float hueAngle =
        sin(
            azimuth * 3.0 +
            elevation * 0.05 +
            t * 0.8) *
        colourSwirlStrength;

    colour = rotateHue(colour, hueAngle);

    colour = applyGlobalColourPulse(colour);

    return colour * density *
        secondaryLayerStrength;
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

    // Full strength below fullNightElevation.
    // Smoothly fades out toward twilightElevation.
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

    // --------------------------------------------------------
    // Solar geometry and twilight
    // --------------------------------------------------------

    float sunLength = dot(sunpos, sunpos);

    float validSun = step(0.0001, sunLength);

    float3 sunDir = (sunLength > 0.0001)
        ? normalize(sunpos)
        : float3(0, 0, 1);

    float solarMask = 1.0;

    if(auroraNightOnly)
    {
        solarMask = calculateSolarVisibility(sunDir);
        solarMask *= validSun;
    }

    // --------------------------------------------------------
    // Test mode
    // --------------------------------------------------------

    if(auroraTestMode)
    {
        solarMask = 1.0;
        depthMask = 1.0;
    }

    // --------------------------------------------------------
    // Lua weather opacity
    // --------------------------------------------------------

    float weatherMask = saturate(auroraVisibility);

    // --------------------------------------------------------
    // Horizon fade
    // --------------------------------------------------------

    float horizonMask = smoothstep(
        horizonStart,
        horizonEnd,
        elevation);

    // --------------------------------------------------------
    // Calculate aurora layers
    // --------------------------------------------------------

    float3 primary = calculateAurora(direction);

    float3 secondary = calculateSecondaryAurora(direction);

    float3 aurora = primary + secondary;

    // --------------------------------------------------------
    // Global visibility and strength
    // --------------------------------------------------------

    float mask =
        depthMask *
        solarMask *
        weatherMask *
        horizonMask;

    aurora *= mask *
        auroraIntensity *
        auroraBrightness;

    // --------------------------------------------------------
    // Atmospheric compositing
    // --------------------------------------------------------

    float3 result = scene.rgb +
        aurora * 0.42;

    scene.rgb = result;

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
