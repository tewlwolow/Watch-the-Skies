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

static const float dis3         = 0.0145;   // displacement strength
static const float timeFactor   = 0.0014;  // movement speed
static const float2 windDir     = float2(0, 1);  // the one direction the swirl moves in
static const float breathe      = 0.36;    // soft expand / contract: 0 = off
static const float haloStrength = 0.6;
static const float incolFactor  = 0.4;

static const float volume       = 0.585;    // strength of the shaded bases: 0 = flat
static const float shadeReach   = 0.014;   // how far toward the sun thickness is read
static const float detailAmount = 0.6;     // fine structure: 0 = off
static const float detailScale  = 5.0;     // size of fine structure: higher = finer

// Direction toward the sun in texture space, whatever way the dome is mapped
float2 sunDirUV(float3 sunDir, float3 eyeV, float2 texc) {
    float3 ex = ddx(eyeV), ey = ddy(eyeV);
    float2 tx = ddx(texc), ty = ddy(texc);
    float3 t = sunDir - eyeV * dot(eyeV, sunDir);

    float xx = dot(ex, ex), xy = dot(ex, ey), yy = dot(ey, ey);
    float xt = dot(ex, t),  yt = dot(ey, t);
    float2 d = (yy * xt - xy * yt) * tx + (xx * yt - xy * xt) * ty;
    return d / max(length(d), 1e-20);
}

float4 CloudsPS(SkyVertOut IN, float2 vpos : VPOS) : COLOR0 {
    float3 eyeV = normalize(IN.skypos.xyz);
    float3 sunDir = normalize(sunPos);

    // Two noise layers drifting the same way at different speeds
    float2 drift = windDir * time * timeFactor;
    float4 n1 = tex2Dbias(sampBaseTex, float4(IN.texcoords * 2 - drift, 0, 4));
    float4 n2 = tex2Dbias(sampBaseTex, float4(IN.texcoords - drift * 0.5 + 0.37, 0, 4));

    // Displacement along the wind only
    float swirl = (n1.r * n1.a + n2.r * n2.a) * 0.25;
    float2 uv = IN.texcoords - windDir * dis3 * swirl;

    float4 ca = tex2D(sampBaseTex, uv);

    // Soft edges that slowly expand and contract
    float4 soft = tex2Dbias(sampBaseTex, float4(uv, 0, 4.5));
    float grow = clamp((n1.a - n2.a) * 2, -1, 1) * breathe;
    ca.rgb = lerp(soft.rgb, ca.rgb, saturate(ca.a * 4));
    float bigger = max(ca.a, saturate(soft.a * 1.6));
    float smaller = ca.a * smoothstep(0.0, 0.8, soft.a);
    ca.a = lerp(ca.a, grow > 0 ? bigger : smaller, abs(grow));

    // Fine detail: a smaller copy of the texture, centred on its average
    float fine = tex2D(sampBaseTex, uv * detailScale - drift * 2).a
               - tex2Dlod(sampBaseTex, float4(0.5, 0.5, 0, 12)).a;
    fine *= detailAmount;
    ca.a = saturate(ca.a * (1 + fine * (1 - ca.a) * 2));  // ragged, wispy edges

    // Thickness here and toward the sun, very blurred so it never draws an edge
    float2 toSun = sunDirUV(sunDir, eyeV, IN.texcoords);
    float sunward = tex2Dbias(sampBaseTex, float4(uv + toSun * shadeReach, 0, 5)).a;
    float thick = 0.5 * smoothstep(0.0, 0.9, soft.a) + 0.5 * smoothstep(0.0, 0.9, sunward);
    thick = saturate(thick + fine * 0.35) * smoothstep(0.05, 0.7, ca.a);

    // Lit cloud colour
    float3 sky = fogColourSky(eyeV).rgb;
    float fogAmount = lerp(0.95, 0.7, saturate(eyeV.z * 3));
    float3 lit = lerp(sunCol.rgb, sky, fogAmount) * ca.rgb;
    float sunLum = dot(sunCol.rgb, float3(0.299, 0.587, 0.114));
    float3 rgb = lerp(ca.rgb, lit, saturate(sunLum * incolFactor));

    // Low sun warms the side facing it, using the sun's own colour
    float lowSun = saturate(1 - abs(sunDir.z) * 3);
    float facing = pow(saturate(dot(eyeV, sunDir) * 0.5 + 0.5), 4);
    float3 sunHue = sunCol.rgb / max(max(sunCol.r, max(sunCol.g, sunCol.b)), 0.001);
    rgb *= lerp(1, sunHue * 1.15, lowSun * facing * 0.5);

    // Sun-coloured halo, faded out as the sun sets
    float halo = pow(max(0, dot(eyeV, sunDir)), 52);
    halo *= saturate(sunDir.z * 4 + 0.4);
    float3 tint = IN.color.rgb + sunCol.rgb * halo * haloStrength * ca.a * (1.5 - ca.a);
    float3 col = tint * rgb;

    // Thick parts take on the sky's colour and darken, as cloud bases do
    float sunSide = 1 - 0.5 * smoothstep(0.8, 0.99, dot(eyeV, sunDir));
    float3 base = lerp(col, sky, 0.6) * 0.75;
    col = lerp(col, base, volume * thick * sunSide * saturate(sunLum * 2));

    float4 c = float4(col, IN.color.a * ca.a);
    c.rgb += ditherSky[vpos.x % 4][vpos.y % 4];
    c.a *= lerp(0.6, 1.0, smoothstep(0.0, 0.2, eyeV.z));
    return c;
}
