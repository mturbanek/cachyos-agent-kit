// Aurora: slow ribbons of light on black, for an OLED screensaver.
// Mostly pure black (pixels off); the ribbons drift so nothing stays lit in place.
// Compiled to aurora.frag.qsb by install.sh (qsb from qt6-shadertools).
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // seconds
    float aspect;    // width / height
    float level;     // overall brightness, 0..1
    vec4 colA;
    vec4 colB;
    vec4 colC;
};

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 5; i++) {
        v += a * noise(p);
        p = p * 2.03 + vec2(1.7, 9.2);
        a *= 0.5;
    }
    return v;
}

// one ribbon: a soft band around a wandering centre line, with vertical
// "curtain" streaks running through it like a real aurora
vec3 ribbon(vec2 p, float t, float seed, vec3 col) {
    float x = p.x;
    float centre = 0.52
        + 0.16 * sin(x * 1.1 + t * 0.045 + seed * 2.3)
        + 0.10 * sin(x * 2.3 - t * 0.031 + seed * 5.1)
        + 0.18 * (fbm(vec2(x * 0.7 + seed * 3.0, t * 0.02 + seed)) - 0.5);
    float width = 0.05 + 0.07 * fbm(vec2(x * 1.3 - t * 0.025, seed * 7.0));
    float d = (p.y - centre) / width;
    // brighter on the lower edge, fading upward, as curtains do
    // (smoothstep, not a hard step: a step drew a thin line along each ribbon)
    float band = exp(-d * d) * mix(0.55, 1.0, smoothstep(-0.6, 0.6, d))
               + 0.35 * exp(-d * d * 0.18) * (1.0 - smoothstep(-0.6, 0.6, d));
    float curtains = 0.25 + 0.95 * pow(fbm(vec2(x * 9.0 + seed * 11.0, p.y * 0.6 - t * 0.06)), 1.6);
    float swell = 0.7 + 0.3 * sin(t * 0.05 + seed * 4.0 + x * 0.6);
    return col * band * curtains * swell;
}

void main() {
    vec2 p = vec2(qt_TexCoord0.x * aspect, 1.0 - qt_TexCoord0.y);
    float t = time;

    vec3 c = ribbon(p, t, 0.0, colA.rgb)
           + 0.8 * ribbon(p + vec2(0.0, 0.07), t * 0.9, 1.7, colB.rgb)
           + 0.6 * ribbon(p - vec2(0.0, 0.11), t * 1.1, 3.9, colC.rgb);

    // keep the top and bottom of the screen dark
    float vignette = smoothstep(0.0, 0.25, p.y) * smoothstep(1.0, 0.7, p.y);
    c *= vignette * level * 3.6;

    // soft roll-off instead of clipping, then a gamma that keeps the dark parts black
    c = c / (1.0 + c);
    c = pow(c, vec3(1.15));
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
