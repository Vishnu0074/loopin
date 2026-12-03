#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform sampler2D uTexture;

out vec4 fragColor;

void main() {
    vec2 pos = FlutterFragCoord().xy;
    vec2 uv = pos / max(uSize, vec2(1.0));

    // Continuous progressive blur: strong at the top, smoothly tapering to 0 at bottom.
    float t = clamp(1.0 - smoothstep(0.15, 0.98, uv.y), 0.0, 1.0);
    float radius = t * 18.0;

    if (radius < 0.25) {
        fragColor = texture(uTexture, uv);
        return;
    }

    vec2 texel = 1.0 / max(uSize, vec2(1.0));
    vec4 acc = vec4(0.0);
    float total = 0.0;

    const float GOLDEN_ANGLE = 2.39996323;
    const int SAMPLES = 16;
    for (int i = 0; i < SAMPLES; i++) {
        float fi = float(i);
        float frac = (fi + 0.5) / float(SAMPLES);
        float r = sqrt(frac) * radius;
        float angle = fi * GOLDEN_ANGLE;
        vec2 offset = vec2(cos(angle), sin(angle)) * r * texel;
        float w = 1.0 - frac * 0.55;
        acc += texture(uTexture, clamp(uv + offset, vec2(0.001), vec2(0.999))) * w;
        total += w;
    }

    fragColor = acc / total;
}
