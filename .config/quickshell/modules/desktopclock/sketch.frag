#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    vec2 texel;
    vec4 inkColor;
    vec4 paperColor;
};
layout(binding = 1) uniform sampler2D fromImage;
layout(binding = 2) uniform sampler2D toImage;

float luma(vec2 uv) { return dot(texture(toImage, uv).rgb, vec3(0.299, 0.587, 0.114)); }

void main() {
    vec2 uv = qt_TexCoord0;
    float tl = luma(uv + texel * vec2(-1, -1)), t = luma(uv + texel * vec2(0, -1)), tr = luma(uv + texel * vec2(1, -1));
    float l  = luma(uv + texel * vec2(-1,  0)), r = luma(uv + texel * vec2(1,  0));
    float bl = luma(uv + texel * vec2(-1,  1)), b = luma(uv + texel * vec2(0,  1)), br = luma(uv + texel * vec2(1,  1));
    float gx = tr + 2.0 * r + br - tl - 2.0 * l - bl;
    float gy = bl + 2.0 * b + br - tl - 2.0 * t - tr;
    float edge = smoothstep(0.08, 0.35, length(vec2(gx, gy)));
    vec4 sketch = vec4(mix(paperColor.rgb, inkColor.rgb, edge), 1.0);

    float across = (uv.x + (1.0 - uv.y) * 0.25) / 1.25;
    float drawT = clamp(progress / 0.55, 0.0, 1.0) * 1.04;
    float fillT = clamp((progress - 0.45) / 0.55, 0.0, 1.0) * 1.12;
    float drawn = 1.0 - smoothstep(drawT - 0.04, drawT, across);
    float filled = 1.0 - smoothstep(fillT - 0.12, fillT, across);

    vec4 col = mix(texture(fromImage, uv), sketch, drawn);
    fragColor = mix(col, texture(toImage, uv), filled) * qt_Opacity;
}
