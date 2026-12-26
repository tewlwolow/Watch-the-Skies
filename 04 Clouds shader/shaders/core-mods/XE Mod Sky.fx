
// XE Mod Sky.fx
// MGE XE 0.16.0
// Sky and cloud rendering. Can be used as a core mod.

// Ordered dithering matrix
static const float ditherSky[4][4] = { 0.001176, 0.001961, -0.001176, -0.001699, -0.000654, -0.000915, 0.000392, 0.000131, -0.000131, -0.001961, 0.000654, 0.000915, 0.001699, 0.001438, -0.000392, -0.001438 };

//------------------------------------------------------------
// Sky and sky reflections

struct SkyVertOut {
    float4 pos : POSITION;
    float4 color : COLOR0;
    float2 texcoords : TEXCOORD0;
    float4 skypos : TEXCOORD1;
};

SkyVertOut SkyVS(StatVertIn IN) {
    SkyVertOut OUT;
    float4 pos = IN.pos;

    // Screw around with skydome, align default mesh with horizon
    if(!hasAlpha) {
        pos.z = 50 * (IN.pos.z + 200);
    }

    pos = mul(pos, world);
    OUT.skypos = float4(pos.xyz - eyePos, 1);

    pos = mul(pos, view);
    OUT.pos = mul(pos, proj);
    OUT.pos.z = 0.999999 * OUT.pos.w;   // Pin z to far plane so it renders to background
    OUT.color = IN.color;
    OUT.texcoords = IN.texcoords;

    return OUT;
}

float4 SkyPS(SkyVertOut IN, float2 vpos : VPOS) : COLOR0 {
    float4 c = 0;

    if(hasAlpha) {
        if (hasBones) {
            // Sun/moon billboard. Sample texture at lod 0 avoiding mip blurring
            c = tex2Dlod(sampBaseTex, float4(IN.texcoords, 0, 0));
        }
        else {
            // Standard texture filtering
            c = tex2D(sampBaseTex, IN.texcoords);
        }
        c *= IN.color;
    }

    if(hasVCol) {
        // Moon shadow cutout. Use colour from scattering for sky (but preserves alpha)
        float4 f = fogColourSky(normalize(IN.skypos.xyz));
        c.rgb = f.rgb + ditherSky[vpos.x % 4][vpos.y % 4];
    }

    return c;
}

//------------------------------------------------------------
// Clouds


//------------
// Vertex cloud shader

SkyVertOut CloudsVS(StatVertIn IN) {
    return SkyVS(IN);
}

//------------
// Pixel cloud shader
// Clouds rendering from XE Mod Sky by Dexter (vtastek) ported to MGE XE >= 0.16.0 and edited by tewlwolow

static const float disSample    = 0.017;  // self-shadow sample distance
static const float dis1         = 2.8;    // warp noise tiling
static const float dis3         = 0.010;   // was 0.018
static const float timeFactor   = 0.0010;  // was 0.0028
static const float haloStrength = 0.4;     // was 0.9
static const float sunAmbMult   = 2.0;
static const float incolFactor  = 0.4;

float4 CloudsPS(SkyVertOut IN, float2 vpos : VPOS) : COLOR0 {
    float3 eyeV = normalize(IN.skypos.xyz);
    float3 sunDir = normalize(sunPos);

    // Two layers drifting in different directions, so the shapes evolve
    float2 nuv1 = IN.texcoords * 2 - time * timeFactor;
    float2 nuv2 = IN.texcoords + float2(0.7, -0.4) * time * timeFactor;
    float4 n1 = tex2D(sampBaseTex, nuv1);
    float4 n2 = tex2D(sampBaseTex, nuv2);

    // One shared offset for U and V, at about the original strength
    float swirl = (n1.r * n1.a + n2.r * n2.a) * 0.25;
    float2 uv = IN.texcoords - dis3 * swirl;

    float4 ca = tex2D(sampBaseTex, uv);

    // Self-shadowing: look toward the sun
    float2 toSun = normalize(sunDir.xy - eyeV.xy + 0.00001);
    float3 density = 0;
    for (int i = 1; i <= 4; i++) {
        float2 offset = disSample * (1 + i / 4.0) * toSun;
        density += tex2D(sampBaseTex, uv + offset).rgb;
    }
    float3 light = saturate(1 - density / 4);

    float3 lit = lerp(saturate(sunAmb * sunAmbMult), sunCol, light);

    // More fog blending at the horizon, more contrast overhead
    float fogAmount = lerp(0.95, 0.7, saturate(eyeV.z * 3));
    lit = lerp(lit, fogColourSky(eyeV).rgb, fogAmount) * ca.rgb;

    float sunLum = dot(sunCol.rgb, float3(0.299, 0.587, 0.114));
    float3 rgb = lerp(ca.rgb, lit, saturate(sunLum * incolFactor));

    float lowSun = saturate(1 - abs(sunDir.z) * 3);
    float facing = pow(saturate(dot(eyeV, sunDir) * 0.5 + 0.5), 4);
    rgb *= lerp(1, float3(1.15, 0.95, 0.8), lowSun * facing);

    // Sun-coloured halo, faded out as the sun sets
    float halo = pow(max(0, dot(eyeV, sunDir)), 52);
    halo *= saturate(sunDir.z * 4 + 0.4);
    float3 tint = IN.color.rgb + sunCol.rgb * halo * haloStrength * ca.a * (1.5 - ca.a);

    float4 c = float4(tint * rgb, IN.color.a * ca.a);
    c.rgb += ditherSky[vpos.x % 4][vpos.y % 4];
    c.a *= lerp(0.6, 1.0, smoothstep(0.0, 0.2, eyeV.z));
    return c;
}
