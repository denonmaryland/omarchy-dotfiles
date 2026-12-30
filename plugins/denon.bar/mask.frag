#version 440
// Shows `source` only where `cut` is opaque, or with inverted = 1 only where
// it is clear. Stands in for Qt5Compat's OpacityMask, which lives in a package
// that Omarchy doesn't ship and that app removals can sweep out.
// Rebuild: /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o mask.frag.qsb mask.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float inverted;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D cut;
void main() {
  float a = texture(cut, qt_TexCoord0).a;
  fragColor = texture(source, qt_TexCoord0) * (mix(a, 1.0 - a, inverted) * qt_Opacity);
}
