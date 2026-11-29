#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Manga print shading, after the screentone / hatching / cross-hatching materials in the team's
// "Manga shaders" Blender set. Smooth shading is re-printed the way a manga page does it:
//   lit areas      -> flat light tone
//   mid shadows    -> screentone: a 45° dot screen whose dots grow as the surface darkens
//   deep shadow    -> diagonal hatching, then cross-hatching in the darkest parts
// Patterns run in the view's own coordinates, so on a perspective-mapped cockpit panel they
// foreshorten with the surface like ink printed on it.

static float luma(half3 c) { return dot(float3(c), float3(0.299, 0.587, 0.114)); }

[[ stitchable ]] half4 mangaTone(float2 p, half4 color,
                                 float spacing,    // screentone cell, points
                                 float strength,   // 0 = untouched, 1 = fully printed
                                 float lo,         // luminance treated as full shadow
                                 float hi,         // luminance treated as fully lit
                                 half4 ink) {
    if (color.a < 0.004h) return color;
    half3 c = color.rgb / color.a;                         // un-premultiply
    float t = clamp((luma(c) - lo) / max(hi - lo, 0.0001), 0.0, 1.0);

    // Screentone: rotated dot screen. A pixel is "lit" when the tone value beats its distance
    // from the dot centre, so dark areas fill with ink dots that merge as t falls.
    float2 q = float2(p.x + p.y, p.x - p.y) * 0.70710678 / spacing;
    float d = length(fract(q) - 0.5) * 1.41421356;         // 0 at dot centre, 1 at the cell corner
    float lit = smoothstep(d - 0.09, d + 0.09, t * 1.08);

    half3 lightTone = min(c * 1.1h + 0.01h, half3(1.0h));
    half3 darkTone = c * 0.52h;
    half3 printed = mix(darkTone, lightTone, half(lit));

    // Hatching below a quarter tone, cross-hatching below a tenth.
    float hs = spacing * 0.85;
    float a1 = abs(fract((p.x + p.y) * 0.70710678 / hs) - 0.5);
    float a2 = abs(fract((p.x - p.y) * 0.70710678 / hs) - 0.5);
    float hatch = (1.0 - smoothstep(0.07, 0.15, a1)) * (1.0 - smoothstep(0.08, 0.26, t));
    float cross = (1.0 - smoothstep(0.07, 0.15, a2)) * (1.0 - smoothstep(0.02, 0.11, t));
    printed = mix(printed, ink.rgb, half(max(hatch, cross) * 0.8));

    half3 outc = mix(c, printed, half(strength));
    return half4(outc * color.a, color.a);
}

// Manga focus lines (shuchūsen): thin wedges converging on `center`, stronger as `amount` → 1.
// Re-seeded a few times a second (`seed`) for the hand-drawn flicker of anime speed lines.
static float hash11(float n) { return fract(sin(n * 127.1) * 43758.5453); }

[[ stitchable ]] half4 speedLines(float2 p, half4 color, float2 center, float amount, float seed, half4 tint, float alpha, float2 size) {
    if (amount <= 0.001) return color;
    float2 v = p - center;
    float r = length(v);
    float a = atan2(v.y, v.x);                             // -pi .. pi
    float n = 150.0;
    float slot = floor((a + M_PI_F) / (2.0 * M_PI_F) * n);
    float frac = fract((a + M_PI_F) / (2.0 * M_PI_F) * n);
    float h = hash11(slot + seed * 17.0);
    float width = 0.12 + 0.3 * hash11(slot * 3.1 + seed);  // share of the slot this wedge covers
    float edge = abs(frac - 0.5) * 2.0;
    float wedge = 1.0 - smoothstep(width * 0.6, width, edge);
    float reach = length(size) * (0.18 + 0.32 * h * (1.2 - amount));  // inner end of each line
    float fade = smoothstep(reach, reach + length(size) * 0.25, r);
    float on = step(0.45, h) * wedge * fade * amount;
    return half4(mix(color.rgb, tint.rgb * color.a, half(on * alpha)), color.a);
}
