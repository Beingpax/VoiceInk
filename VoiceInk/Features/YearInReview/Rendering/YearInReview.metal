#include <metal_stdlib>
using namespace metal;

// Every position is computed from the light's index, so nothing is stored.

struct Uniforms {
    float4x4 matrix;
    float4 frame;    // shift x, shift y, aspect, point size
    float4 pointer;  // x, y, time, transition progress
    float4 days;     // biggest day, day under the pointer, streak length, empty days in the first week
    float4 story;    // share of time saved, day count, far scale, daypart
    float4 modes;    // heights of the first four columns
    float2 extra;    // height of the fifth column, interrupted progress
    int4 shapes;     // from, to, interrupted from (or -1)
};

struct ArtPoint {
    float4 place;    // x, y, depth or layer, unused
    float4 color;
};

struct Light {
    float3 p;
    float3 c;
};

constant float3 BLUE = float3(0.19, 0.26, 1.0);
constant float3 PALE = float3(0.70, 0.73, 1.0);
constant float3 VIOLET = float3(0.48, 0.30, 1.0);
constant float3 SKY = float3(0.30, 0.79, 0.94);
// Glows as the Dashboard's amber.
constant float3 GOLD = float3(1.0, 0.66, 0.20);
constant float3 AMBER = float3(1.0, 0.56, 0.10);
constant float3 CORAL = float3(1.0, 0.42, 0.24);
constant float3 PINK = float3(0.96, 0.35, 0.62);
constant uint ART_COUNT = 65536;

static float3 randomized(uint index, uint salt) {
    uint3 v = uint3(index, salt, 7u) * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return float3(v) / 4294967295.0;
}

static float hash1(float x) { return fract(sin(x * 127.1) * 43758.5453); }

static float3 onSphere(float2 r) {
    float y = 2.0 * r.x - 1.0;
    float q = sqrt(max(0.0, 1.0 - y * y));
    float b = 2.0 * M_PI_F * r.y;
    return float3(q * cos(b), y, q * sin(b));
}

static float2 turn(float2 v, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

static float3 folds(float3 p, float t) {
    for (int i = 1; i < 5; i++) {
        float f = float(i);
        p += 0.42 / f * sin(p.yzx * f * 1.55 + t + float3(0.0, 2.1, 4.2) * f);
    }
    return p;
}

// A point in a bar with round ends.
static float2 capsule(float a, float b, float len, float w) {
    float along = a * len, bend = saturate((w - min(along, len - along)) / w);
    return float2(along, (2.0 * b - 1.0) * w * sqrt(1.0 - bend * bend));
}

// MARK: - Shapes

static Light seedShape(float3 h, float t) {
    return { onSphere(h.xy) * 0.022 * h.z * h.z * (1.0 + 0.25 * sin(t * 2.2)), float3(0.75, 0.80, 1.0) * 0.012 };
}

static Light cloudShape(float3 h, float t) {
    float3 p = folds(onSphere(h.xy) * pow(h.z, 0.45) * 1.15, t * 0.11);
    p.xz = turn(p.xz, t * 0.05);
    float3 c = mix(PALE, BLUE, smoothstep(0.2, 1.3, length(p)));
    c = mix(c, VIOLET, smoothstep(0.1, 0.9, sin(p.x * 2.0 + p.y * 3.0) * 0.5 + 0.5) * 0.6);
    c = mix(c, PINK, smoothstep(0.72, 1.0, sin(p.z * 2.4 - p.x * 1.7) * 0.5 + 0.5) * 0.55);
    return { p, c * 0.30 };
}

// One building per day and one column per week.
static Light cityShape(float3 h, float3 g, float day, float loud, float t, constant Uniforms &u) {
    float weeks = ceil((u.story.y + u.days.w) / 7.0), cell = min(0.30, 5.0 / weeks), wall = cell * 0.38;
    bool isGround = g.z < 0.07, isRoof = h.z < 0.25;
    if (isGround) day = floor(g.x * u.story.y);
    float week = floor((day + u.days.w) / 7.0), weekday = day + u.days.w - week * 7.0;
    float3 base = float3((week - (weeks - 1.0) * 0.5) * cell, -0.62, (weekday - 3.0) * cell);

    float side = floor(h.x * 4.0), along = (fract(h.x * 4.0) * 2.0 - 1.0) * wall;
    float2 at = side < 2.0 ? float2(along, side < 1.0 ? wall : -wall) : float2(side < 3.0 ? wall : -wall, along);
    if (isGround) return { base + float3(at.x, 0.0, at.y), BLUE * 0.13 };

    float tall = (0.02 + 1.25 * pow(loud, 0.9)) * (1.0 + 0.03 * sin(t * 1.5 + week * 0.6 + weekday));
    float y = isRoof ? tall : h.y * tall, k = y / 1.25;
    if (isRoof) at = (g.xy * 2.0 - 1.0) * wall;
    float3 c = mix(mix(BLUE, VIOLET, smoothstep(0.05, 0.45, k)), PINK, smoothstep(0.35, 0.95, k)) * 0.16;
    if (isRoof) c = mix(c * 2.0, PALE * 0.3, 0.4);
    float glow = (isRoof ? 1.6 : 0.8) * (weeks > 14.0 ? 1.0 : 0.45);
    if (u.days.y < 0.0 && abs(day - u.days.x) < 0.5) c = GOLD * glow;
    if (abs(day - u.days.y) < 0.5) c = float3(1.0, 0.95, 0.85) * glow;
    return { base + float3(at.x, y, at.y), c };
}

static float3 chainPath(float k, float links) {
    if (links <= 14.0) {
        float b = k * 2.0 * M_PI_F;
        return float3(mix(-1.12, 1.12, k), 0.28 * sin(b) + (k - 0.5) * 1.1, 0.35 * cos(b));
    }
    float b = 0.5 * M_PI_F + k * 2.0 * M_PI_F * clamp(links / 20.0, 1.5, 7.0);
    return float3(0.85 * cos(b), mix(-1.0, 1.0, k), 0.85 * sin(b));
}

// An unbroken chain with one link per day.
static Light chainShape(float3 h, float3 g, float t, constant Uniforms &u) {
    float links = u.days.z, i = floor(g.x * links), k = (i + 0.5) / links;
    float3 middle = chainPath(k, links), step = chainPath(k + 0.5 / links, links) - chainPath(k - 0.5 / links, links);
    float3 forward = normalize(step), up = normalize(cross(forward, float3(0.0, 0.0, 1.0))), out = cross(forward, up);
    // Every other link is turned a quarter.
    float tilt = 0.80 + 0.12 * sin(t + i) + (fmod(i, 2.0) > 0.5 ? 0.5 * M_PI_F : 0.0);
    float3 across = up * cos(tilt) + out * sin(tilt), face = out * cos(tilt) - up * sin(tilt);

    float len = length(step) * 0.70, b = 2.0 * M_PI_F * h.x, e = 2.0 * M_PI_F * h.z, tube = len * 0.12 * sqrt(h.y);
    float2 d = float2(cos(b), sin(b)), at = sign(d) * pow(abs(d), 0.75) * float2(len, len * 0.62) + d * tube * cos(e);
    float3 c = mix(mix(CORAL, AMBER, smoothstep(0.0, 0.6, k)), float3(1.0, 0.80, 0.40), smoothstep(0.5, 1.0, k));
    float shine = pow(0.5 + 0.5 * sin(k * 9.0 - t * 2.0), 10.0);
    return { middle + forward * at.x + across * at.y + face * tube * sin(e), c * (0.60 + 0.5 * sin(e)) * (0.24 + 0.35 * shine) };
}

static Light appShape(float3 h, float3 g, float t, device const ArtPoint *art) {
    ArtPoint a = art[uint(h.x * 255.99) * 256 + uint(h.y * 255.99)];
    float3 p = float3(float2(a.place.xy) * 1.22 + (g.xy - 0.5) * 0.008, 0.10 * (g.z - 0.5));
    p.xz = turn(p.xz, 0.22 * sin(t * 0.5));
    p.y += 0.03 * sin(t * 0.8);
    return { p, float3(a.color.rgb) * 0.34 };
}

// A podium of light with the favorite in gold.
static Light modesShape(float3 h, float3 g, float t, constant Uniforms &u) {
    const float3 colors[5] = { GOLD, BLUE, VIOLET, PINK, SKY };
    const float slots[5] = { 0.0, -1.0, 1.0, -2.0, 2.0 };
    const float talls[5] = { u.modes.x, u.modes.y, u.modes.z, u.modes.w, u.extra.x };
    int count = 0;
    float sum = 0.0;
    for (int i = 0; i < 5; i++) { count += talls[i] > 0.0 ? 1 : 0; sum += talls[i]; }
    const float floorY = -0.95, radius = count > 3 ? 0.21 : 0.25;
    float b = 2.0 * M_PI_F * h.y;
    if (h.x > 0.90) {
        // Ripples on the floor
        float ring = floor(g.x * 9.0), r = 0.42 + ring * 0.17 + 0.012 * g.y + 0.03 * sin(t * 0.8 - ring * 0.7);
        return { float3(1.35 * r * cos(b), floorY - 0.02, r * sin(b)), mix(BLUE, VIOLET, g.x) * 0.22 * (1.0 - ring / 10.0) };
    }
    float at = h.x / 0.90 * sum;
    int k = 0;
    while (k < count - 1 && at >= talls[k]) at -= talls[k++];
    float tall = talls[k], x = (slots[k] + (count % 2 == 0 ? 0.5 : 0.0)) * (count > 3 ? 0.62 : 0.72);
    float3 base = float3(x, floorY, 0.0), color = colors[k];
    if (g.x > 0.98) {
        // Sparks rise from each column.
        float life = fract(g.y + t * 0.10 * (0.6 + 0.8 * g.z)), r = radius * sqrt(h.z) * (1.0 - 0.6 * life);
        float rise = (0.25 + 0.55 * h.z) * (k == 0 ? 1.0 : 0.5) * life;
        return { base + float3(r * cos(b + life), tall + rise, r * sin(b + life)), color * 0.8 * pow(1.0 - life, 1.5) };
    }
    if (g.x > 0.80) {
        float r = radius * sqrt(h.z);
        return { base + float3(r * cos(b), tall, r * sin(b)), mix(color, float3(1.0), 0.35) * 0.36 };
    }
    // Stacked discs, with a pulse climbing through them.
    const float step = 0.075;
    float disc = floor(h.z * tall / step), y = min((disc + 0.15 + 0.55 * g.y) * step, tall);
    float pulse = pow(0.5 + 0.5 * sin(y * 5.0 - t * 1.8 + float(k) * 2.0), 6.0);
    float r = radius * pow(g.z, 0.15);
    return { base + float3(r * cos(b), y, r * sin(b)), mix(color, PALE, k == 0 ? 0.0 : 0.25) * (0.17 + 0.10 * y / tall + 0.14 * pulse) };
}

static Light wordsShape(float3 h, float3 g, float t, device const ArtPoint *art) {
    if (g.z > 0.94) return { folds(onSphere(h.yz) * 1.9 * pow(g.x, 0.4), t * 0.08), VIOLET * 0.14 };
    ArtPoint a = art[uint(h.x * 255.99) * 256 + uint(h.y * 255.99)];
    float k = float(a.place.z);
    float3 p = float3(float2(a.place.xy) + (g.xy - 0.5) * (k < 0.5 ? 0.007 : 0.0035), (h.z - 0.5) * (k < 0.5 ? 0.08 : k < 8.5 ? 0.04 : 0.012));
    p.y += 0.010 * sin(t * 0.9 + k * 5.0 + p.x * 2.0);
    p.x += 0.005 * sin(t * 0.7 + k * 9.0);
    return { p, k < 0.5 ? mix(float3(1.0), AMBER, 0.35 + 0.4 * h.z) * 0.34 : float3(a.color.rgb) * 0.27 };
}

static Light bookShape(float3 h, float3 g, float t) {
    const float sheets = 72.0;
    float i = floor(h.x * sheets), turnAt = fract(i / sheets + t * 0.018);
    float angle = M_PI_F * smoothstep(0.30, 0.70, turnAt);
    float line = floor(h.y * 25.0), len = 0.55 + 0.45 * hash1(i * 3.1 + line * 7.7);
    if (fmod(line + i, 7.0) < 0.5) len *= 0.45;
    bool edge = g.x > 0.88;
    float word = floor(h.z * len * 13.0);
    float x = 0.12 + (word + 0.08 + 0.78 * g.y * (0.5 + 0.5 * hash1(word + line * 13.0 + i))) / 13.0 * 0.80;
    float z = (line + 0.5 + (g.z - 0.5) * 0.34) / 25.0 * 1.42 - 0.71;
    if (edge) {
        float side = g.y * 4.0;
        if (side < 1.0) { x = h.z; z = -0.8; } else if (side < 2.0) { x = h.z; z = 0.8; } else { x = 1.0; z = h.z * 1.6 - 0.8; }
    }
    float air = sin(angle);
    float bend = 0.20 * sin(x * M_PI_F) * air * (angle < M_PI_F * 0.5 ? 1.0 : -1.0) + 0.10 * sin(x * M_PI_F) * (1.0 - air);
    float a = angle + bend * 0.9;
    float stack = 0.12 * (turnAt < 0.5 ? 0.3 - min(turnAt, 0.3) : max(turnAt, 0.7) - 0.7);
    float3 p = float3(cos(a) * x * 1.08, sin(a) * x * 1.08 + 0.07 * sin(x * M_PI_F) * (1.0 - air) - stack - 0.33, z);
    float3 c = edge ? BLUE * 0.30 : mix(PALE, float3(1.0), 0.3) * 0.24;
    return { p, c * (0.35 + 1.1 * air + 0.35 * step(0.27, turnAt) * step(turnAt, 0.73)) };
}

// Speech goes in, rough words come out, then clean lines of text.
static Light speedShape(float3 h, float3 g, float t) {
    if (h.y < 0.14) {
        float side = h.z < 0.5 ? -0.72 : 0.72, b = 2.0 * M_PI_F * g.x;
        float r = 0.62 + 0.006 * sin(b * 8.0 + t * 4.0) + 0.03 * pow(g.y, 3.0);
        float3 c = (side < 0.0 ? BLUE : PINK) * 1.15 + PALE * 0.6 * pow(fract(g.x - t * 0.35), 6.0);
        return { float3(side + (g.z - 0.5) * 0.03, r * sin(b), r * cos(b)), c };
    }
    // Two words share each cell, so the gaps stay even.
    const float cells = 7.0, span = 4.4, width = span / cells, gap = 0.09, tall = 0.040;
    float line = floor(h.z * 4.0), place = h.x * cells, cell = floor(place), across = fract(place);
    float split = 0.34 + 0.38 * hash1(cell * 7.3 + line * 31.7), second = step(split, across);
    float start = second * split, room = mix(split, 1.0 - split, second), word = cell * 2.0 + second + line * 41.0;
    float middle = fract((cell + start + room * 0.5 + hash1(line + 3.0)) / cells + t * 0.035) * span - span * 0.5;
    float x = middle + (across - start - room * 0.5) * width;
    // Each stage changes exactly where it meets its ring.
    float heard = smoothstep(-0.75, -0.71, x), polished = smoothstep(0.42, 0.70, middle);

    const float pitch = 0.088, thick = 0.028;
    float bar = floor(x / pitch), loud = 0.10 + 0.78 * abs(sin(bar * 0.9 - t * 1.6) * sin(bar * 0.37 + t * 0.9 + 0.6));
    float high = g.x * loud, bow = saturate((thick - min(high, loud - high)) / thick);
    float3 voice = float3((bar + 0.5) * pitch + (2.0 * g.y - 1.0) * thick * sqrt(1.0 - bow * bow), high - loud * 0.5, 0.03 * (g.z - 0.5));

    float reach = (room - gap) * width * 0.5, along = ((across - start) / room * 2.0 - 1.0) * reach;
    float bend = saturate((abs(along) - reach + tall) / tall), rough = 1.0 - polished;
    float2 at = turn(float2(along, (g.y * 2.0 - 1.0) * tall * sqrt(1.0 - bend * bend)), rough * (hash1(word + 5.0) - 0.5) * 0.8);
    float3 text = float3(middle + at.x, (1.5 - line) * 0.21 + at.y, (g.z - 0.5) * 0.02);
    text.y += rough * 0.07 * sin(word + t * 1.3);
    text.z += rough * 0.25 * (hash1(word + 9.0) - 0.5);

    float3 c = mix(mix(BLUE, VIOLET, heard), mix(PALE, float3(1.0), 0.4), polished) * mix(0.34, 0.26, heard);
    return { mix(voice, text, heard), c * smoothstep(2.2, 1.8, abs(middle)) };
}

static Light macShape(float3 h, float3 g, float t) {
    float part = h.x;
    if (part < 0.70) {
        float2 q;
        float3 c;
        if (part < 0.56) {
            float n = floor(h.y * 33.0), middle = 1.0 - abs(n - 16.0) / 17.0;
            float loud = 0.06 + 0.44 * middle * (0.5 + 0.5 * sin(t * 4.0 + n * 0.75) * sin(t * 1.7 + n * 0.31));
            float2 bar = capsule(g.x, g.y, loud * 2.0, 0.020);
            q = float2((n - 16.0) / 16.0 + bar.y, bar.x - loud);
            c = mix(BLUE, PALE, abs(g.x * 2.0 - 1.0)) * 0.30;
        } else {
            float side = g.x * 3.3;
            q = side < 1.0 ? float2(h.y * 2.4 - 1.2, 0.77) : side < 2.0 ? float2(h.y * 2.4 - 1.2, -0.77)
                : float2(g.y < 0.5 ? -1.2 : 1.2, h.y * 1.54 - 0.77);
            q += (g.yz - 0.5) * 0.012;
            c = PALE * 0.30;
        }
        return { float3(q.x, q.y * cos(0.32) + 0.12, -q.y * sin(0.32) - 0.62), c };
    }
    float2 k;
    float3 c;
    if (part < 0.92) {
        float2 n = floor(float2(h.y * 14.0, g.x * 5.0));
        k = float2((n.x + 0.5 + (g.y - 0.5) * 0.74) / 14.0 * 2.1 - 1.05, (n.y + 0.5 + (g.z - 0.5) * 0.70) / 5.0 * 0.62 + 0.06);
        c = BLUE * 0.16 + PALE * 0.6 * pow(max(0.0, sin(t * 2.2 + hash1(n.x + n.y * 17.0) * 40.0)), 24.0);
    } else {
        float side = g.x * 4.0, d = g.y;
        k = side < 1.0 ? float2(d * 2.4 - 1.2, 1.28) : side < 2.0 ? float2(-1.2, d * 1.28)
            : side < 3.0 ? float2(1.2, d * 1.28) : float2((d - 0.5) * 0.8, side < 3.5 ? 0.78 : 1.18);
        c = PALE * 0.26;
    }
    return { float3(k.x, -0.62, -0.38 + k.y), c };
}

static float glassRadius(float k) { return 0.035 + 0.62 * pow(sin(0.62 * M_PI_F * k), 1.5); }

// The hourglass runs backwards: talking time flows up and becomes time saved.
static Light hourglassShape(float3 h, float3 g, float t, float saved) {
    const float height = 1.12;
    float b = 2.0 * M_PI_F * h.y, full = 0.86 * pow(saved, 0.36), heap = 0.62 * (1.0 - saved);
    float3 p, c;
    if (h.x < 0.20) {
        float k = h.z * 2.0 - 1.0, r = glassRadius(abs(k)) + 0.012;
        p = float3(r * cos(b), k * height, r * sin(b));
        c = mix(BLUE, PALE, 0.35 + 0.4 * g.x) * 0.16;
    } else if (h.x < 0.28) {
        float side = h.z < 0.5 ? -1.0 : 1.0, r = 0.70 + 0.025 * g.x * g.x;
        p = float3(r * cos(b), side * (height + 0.05 * g.y), r * sin(b));
        c = mix(BLUE, PALE, g.x) * 0.24;
    } else if (h.x < 0.68) {
        float k = full * pow(fract(h.z + t * 0.012), 0.42), rim = pow(g.x, 0.32), r = glassRadius(k) * 0.94 * rim;
        float top = smoothstep(0.90, 1.0, k / full);
        p = float3(r * cos(b + t * 0.08), k * height + top * (0.05 * (1.0 - rim) + 0.012 * sin(r * 16.0 - t * 2.4)), r * sin(b + t * 0.08));
        c = mix(mix(CORAL, GOLD, smoothstep(0.0, 0.45, k / full)), float3(1.0, 0.84, 0.50), 0.6 * top) * (0.20 + 0.16 * step(0.93, g.z));
    } else if (h.x < 0.84) {
        float r = sqrt(g.x), k = 1.0 - heap * 1.7 * pow(h.z, 0.8) * (1.0 - 0.75 * r);
        p = float3(0.94 * r * glassRadius(k) * cos(b), -k * height, 0.94 * r * glassRadius(k) * sin(b));
        c = mix(BLUE, PALE, 0.5 * h.z + 0.3 * step(0.9, g.z)) * 0.24;
    } else if (h.x < 0.93) {
        float up = fract(h.z + t * 0.16 * (0.8 + 0.4 * g.y)), from = -(1.0 - heap * 1.6);
        float y = mix(from, full, up), r = (0.010 + 0.020 * g.x) * (1.0 + 1.5 * smoothstep(0.2, 0.0, up));
        p = float3(r * cos(b), y * height, r * sin(b));
        c = mix(mix(BLUE, PALE, 0.5), GOLD, smoothstep(-0.35, 0.10, y)) * 0.34 * mix(1.0, 0.3, smoothstep(0.05, 0.35, y));
    } else if (h.x < 0.96) {
        // Grains leap where the stream breaks the surface.
        float life = fract(h.z + t * 0.45), r = 0.02 + life * 0.36 * g.x;
        p = float3(r * cos(b), full * height + (0.04 + 0.12 * g.y) * 4.0 * life * (1.0 - life), r * sin(b));
        c = GOLD * 0.6 * (1.0 - life);
    } else {
        p = folds(onSphere(h.yz) * 1.9 * pow(g.x, 0.4), t * 0.08);
        c = mix(VIOLET, AMBER, step(0.7, g.y)) * 0.13;
    }
    p.xz = turn(p.xz, 0.15 * sin(t * 0.3));
    p.xy = turn(p.xy, -0.10 + 0.025 * sin(t * 0.6));
    return { p, c };
}

static Light voiceTypeShape(float3 h, float3 g, float t, int part) {
    bool night = part == 3, day = part == 1;
    float height = day ? 0.54 : night ? 0.52 : part == 2 ? -0.10 : 0.02;
    float size = day ? 0.58 : night ? 0.56 : 0.78;
    float3 low = part == 2 ? VIOLET : night ? BLUE : day ? CORAL : PINK;
    float3 high = part == 2 ? CORAL : night ? PALE : day ? float3(1.0, 0.74, 0.30) : AMBER;
    const float sea = -0.12;
    if (h.x < 0.40) {
        float3 p = onSphere(h.yz) * size * (1.0 + 0.06 * g.x);
        float3 c;
        if (night) {
            // Crescent
            float lit = smoothstep(0.50, 0.56, length(p.xy - float2(0.26, 0.12)));
            c = mix(BLUE, PALE, g.y) * (0.03 + 0.42 * lit);
        } else {
            float band = step(0.25 + 0.32 * smoothstep(0.4, -0.1, p.y), fract(p.y * 9.0 - t * 0.12));
            c = mix(low, high, smoothstep(-0.1, 0.75, p.y / size * 0.78)) * 0.36 * (0.25 + (day ? 1.0 : band));
        }
        p.y += height;
        if (p.y < sea) p.y = sea - 0.02 * g.y;
        return { p, c * 0.95 };
    }
    if (h.x < 0.48) {
        if (night || (part == 2 && h.y < 0.25)) {
            // Stars
            float n = floor(g.x * 170.0);
            float3 p = float3((hash1(n) - 0.5) * 6.0, 0.35 + hash1(n + 9.0) * 1.4, -1.2 + hash1(n + 21.0));
            return { p + (g - 0.5) * 0.012, PALE * 0.10 * (0.6 + 0.4 * sin(t * 1.4 + n)) };
        }
        float n = floor(g.x * 28.0), b = n / 28.0 * (day ? 2.0 : 1.0) * M_PI_F;
        float r = size + 0.20 + 0.55 * (day ? 0.6 : 1.0) * pow(g.y, 1.6) * (0.6 + 0.4 * sin(n * 2.4 + t * 1.6));
        return { float3(cos(b) * r, height + sin(b) * r, (h.z - 0.5) * 0.04), mix(high, CORAL, g.y) * 0.6 * (1.0 - g.y) };
    }
    if (h.x < 0.76) {
        float z = (floor((h.y * 3.8 - 1.8) * 16.0) + 0.5) / 16.0, x = (h.z - 0.5) * 7.0;
        float y = -0.25 + 0.02 * sin(x * 0.9 + t * 0.4 + z) + 0.03 * sin(x * 3.0 + t + z * 4.0) + 0.02 * sin(x * 1.3 - t * 0.7 + z * 7.0);
        return { float3(x, y, z), BLUE * 0.16 };
    }
    float side = g.x < 0.5 ? -1.0 : 1.0;
    if (h.x < 0.82) {
        // Clouds
        float n = floor(g.x * 4.0), len = 0.55 + 0.6 * hash1(n + 3.0);
        float2 q = capsule(h.y, h.z, len, 0.012 + 0.014 * hash1(n + 7.0));
        float x = side * (1.15 + 0.8 * hash1(n + 1.0)) + 0.10 * sin(t * 0.15 + n) + q.x - len * 0.5;
        float fade = smoothstep(0.0, 0.3, h.y) * smoothstep(1.0, 0.7, h.y);
        return { float3(x, 0.38 + 0.15 * n + q.y, 0.25), mix(low, high, 0.3 + 0.5 * hash1(n)) * 0.11 * fade };
    }
    // Hills on both sides
    float ridge = 0.34 * smoothstep(0.0, 0.5, h.y) * (0.65 + 0.35 * sin(h.y * 9.0 + side)) + 0.05 * sin(h.y * 31.0 + side * 2.0);
    float3 p = float3(side * (1.0 + 2.2 * h.y), -0.14 + max(ridge, 0.0) * pow(h.z, 0.25), -0.7);
    return { p, mix(BLUE, VIOLET, h.z) * 0.11 };
}

static Light yearShape(float3 h, float3 g, float t, device const ArtPoint *art) {
    if (g.z > 0.93) return { folds(onSphere(h.yz) * 2.1 * pow(g.x, 0.4), t * 0.08), VIOLET * 0.12 };
    ArtPoint a = art[uint(h.x * 255.99) * 256 + uint(h.y * 255.99)];
    float depth = (h.z - 0.5) * 0.34;
    float3 p = float3(float2(a.place.xy) + (g.xy - 0.5) * 0.008, depth);
    p.z += 0.05 * sin(p.x * 4.0 + t * 1.3);
    p.y += 0.018 * sin(p.x * 5.0 - t * 1.6);
    float f = float(a.place.x) / 3.6 + 0.5;
    float3 c = mix(BLUE, VIOLET, smoothstep(0.0, 0.4, f));
    c = mix(c, PINK, smoothstep(0.35, 0.7, f));
    c = mix(c, AMBER, smoothstep(0.7, 1.0, f));
    return { p, mix(c, float3(1.0), 0.35 * smoothstep(0.05, 0.17, depth)) * 0.34 };
}

static Light lightFor(int shape, float3 h, float3 g, float day, float loud, constant Uniforms &u,
                      device const ArtPoint *art) {
    float t = u.pointer.z;
    switch (shape) {
    case 0: return seedShape(h, t);
    case 1: return cloudShape(h, t);
    case 2: return cityShape(h, g, day, loud, t, u);
    case 3: return chainShape(h, g, t, u);
    case 4: return appShape(h, g, t, art + ART_COUNT * 2);
    case 5: return modesShape(h, g, t, u);
    case 6: return wordsShape(h, g, t, art + ART_COUNT);
    case 7: return bookShape(h, g, t);
    case 8: return speedShape(h, g, t);
    case 9: return macShape(h, g, t);
    case 10: return hourglassShape(h, g, t, u.story.x);
    case 11: return voiceTypeShape(h, g, t, int(u.story.w));
    default: return yearShape(h, g, t, art);
    }
}

// MARK: - Lights

struct LightVertex {
    float4 position [[position]];
    float size [[point_size]];
    half3 color [[flat]];
};

static Light travel(Light from, Light to, bool isBirth, float progress, float t, float3 h, float3 g) {
    float e;
    if (isBirth) {
        e = 1.0 - pow(1.0 - saturate((progress - g.z * 0.11) / 0.89), 4.0);
    } else {
        float k = saturate((progress - g.z * 0.4) / 0.6);
        e = k * k * k * (k * (k * 6.0 - 15.0) + 10.0);
    }
    float m = sin(M_PI_F * e);
    float3 p = mix(from.p, to.p, e);
    p += m * 0.55 * sin(p.yzx * 2.6 + float3(0.0, 2.0, 4.0) + t * 0.5 + h * 1.4);
    p.xz = turn(p.xz, m * 0.5);
    return { p, mix(from.c, to.c, e) * (1.0 + m * 0.25) };
}

// How far lights move from the pointer, and how much they brighten.
static float2 pointerEffect(int shape) {
    return shape == 0 ? float2(0.0) : shape == 2 ? float2(0.0, 0.3) : float2(0.085, 0.9);
}

vertex LightVertex yearLightVertex(uint id [[vertex_id]],
                                   constant Uniforms &u [[buffer(0)]],
                                   device const ushort *days [[buffer(1)]],
                                   constant float *loudness [[buffer(2)]],
                                   device const ArtPoint *art [[buffer(3)]]) {
    float3 h = randomized(id, 1u), g = randomized(id, 2u);
    float day = float(days[id]), loud = loudness[days[id]], t = u.pointer.z, progress = u.pointer.w;
    Light light = lightFor(u.shapes.y, h, g, day, loud, u, art);

    if (progress < 1.0) {
        Light from = lightFor(u.shapes.x, h, g, day, loud, u, art);
        // Continue from an interrupted move.
        if (u.shapes.z >= 0) {
            from = travel(lightFor(u.shapes.z, h, g, day, loud, u, art), from, u.shapes.z == 0, u.extra.y, t, h, g);
        }
        light = travel(from, light, u.shapes.x == 0, progress, t, h, g);
    }

    float4 clip = u.matrix * float4(light.p, 1.0);
    float w = clip.w, scale = u.story.z;
    float2 screen = clip.xy / w + u.frame.xy, aspect = float2(u.frame.z, 1.0);

    float2 away = (screen - u.pointer.xy) * aspect;
    float near = dot(away, away);
    float2 effect = mix(pointerEffect(u.shapes.x), pointerEffect(u.shapes.y), saturate(progress));
    screen += normalize(away + 1e-5) / aspect * effect.x * exp(-near * 38.0);
    float3 c = light.c * (1.0 + effect.y * exp(-near * 45.0));

    float size = u.frame.w * 3.6 * mix(1.0, scale, 0.75) / w;
    float blur = saturate(abs(w / scale - 3.9) * 0.35);
    size *= 1.0 + blur * 0.8;
    c /= 1.0 + blur * 1.1;
    if (size < 1.0) c *= size * size;

    LightVertex out;
    out.position = float4(screen * w, clip.z, w);
    out.size = max(size, 1.0);
    out.color = half3(c);
    return out;
}

fragment half4 yearLightFragment(LightVertex in [[stage_in]], float2 at [[point_coord]]) {
    float2 q = at * 2.0 - 1.0;
    float d = dot(q, q);
    if (d > 1.0) discard_fragment();
    return half4(in.color * half(1.0 - d * 0.7), 1.0h);
}

// MARK: - Glow and final picture

struct ScreenVertex {
    float4 position [[position]];
    float2 uv;
};

vertex ScreenVertex yearScreenVertex(uint id [[vertex_id]]) {
    float2 corner = float2((id << 1) & 2, id & 2);
    return { float4(corner * 2.0 - 1.0, 0.0, 1.0), float2(corner.x, 1.0 - corner.y) };
}

constexpr sampler smooth(filter::linear, address::clamp_to_edge);

fragment half4 yearBlurFragment(ScreenVertex in [[stage_in]], texture2d<half> image [[texture(0)]],
                                constant float2 &offset [[buffer(0)]]) {
    const half weights[4] = { 0.195h, 0.122h, 0.054h, 0.016h };
    half3 c = image.sample(smooth, in.uv).rgb * 0.227h;
    for (int i = 0; i < 4; i++) {
        float2 k = offset * (float(i + 1) * 1.4);
        c += (image.sample(smooth, in.uv + k).rgb + image.sample(smooth, in.uv - k).rgb) * weights[i];
    }
    return half4(min(c, 60.0h), 1.0h);
}

struct Finish {
    float4 tint;   // rgb, exposure
    float4 frame;  // aspect, time, daylight, true color
};

// Turns a light's color into one that reads on paper. White light becomes periwinkle.
static float3 pigment(float3 light) {
    float3 hue = light / max(max(light.r, light.g), max(light.b, 1e-4));
    hue = (1.0 - exp(-1.1 * hue)) / (1.0 - exp(-1.1));
    float strength = 1.0 - min(hue.r, min(hue.g, hue.b));
    hue = mix(float3(0.42, 0.47, 1.0), hue, smoothstep(0.02, 0.12, strength));
    strength = 1.0 - min(hue.r, min(hue.g, hue.b));
    float warm = smoothstep(0.0, 0.6, hue.r - hue.b), wanted = mix(0.60, 0.88, warm);
    hue = 1.0 - (1.0 - hue) * max(1.0, wanted / strength);
    return hue * min(1.0, mix(0.60, 0.72, warm) / dot(hue, float3(0.30, 0.59, 0.11)));
}

fragment half4 yearFinishFragment(ScreenVertex in [[stage_in]], constant Finish &finish [[buffer(0)]],
                                  texture2d<half> lights [[texture(0)]], texture2d<half> glow [[texture(1)]],
                                  texture2d<half> haze [[texture(2)]]) {
    float3 sharp = float3(lights.sample(smooth, in.uv).rgb), near = float3(glow.sample(smooth, in.uv).rgb);
    float3 far = float3(haze.sample(smooth, in.uv).rgb);
    float2 q = (in.uv - 0.5) * float2(finish.frame.x, 1.0);
    float spread = exp(-dot(q, q) * 2.6), daylight = finish.frame.z;

    // Dark mode
    float3 c = 1.0 - exp(-(sharp + near * 0.55 + far * 0.75) * finish.tint.w);
    float3 back = float3(0.018, 0.020, 0.052) + finish.tint.rgb * 0.075 * spread;
    c = (back * (1.0 - c) + c) * (1.0 - 0.35 * smoothstep(0.45, 1.15, length(q)));

    // Light mode uses the same lights as ink, so both look alike.
    if (daylight > 0.0) {
        float3 paper = mix(float3(0.955, 0.957, 0.985), 0.90 + 0.10 * finish.tint.rgb, 0.45 * spread);
        float3 dots = sharp + near * 0.25, halo = near * 0.35 + far * 0.6;
        float bright = max(dots.r, max(dots.g, dots.b)), soft = max(halo.r, max(halo.g, halo.b));
        float3 wash = mix(pow(halo / max(soft, 1e-4), 1.3), 0.45, finish.frame.w);
        float3 day = paper * mix(1.0, wash, 0.42 * (1.0 - exp(-soft * finish.tint.w * 1.2)));
        float glint = smoothstep(1.2, 3.0, bright / max(max(near.r, max(near.g, near.b)), 1e-4));
        float3 color = mix(pigment(dots) * mix(0.92, 1.0, glint), float3(1.0), 0.22 * glint);
        float cover = smoothstep(0.08, 0.85, 1.0 - exp(-bright * finish.tint.w));
        // An app icon keeps its own colors, dark ones included.
        float solid = max(sharp.r, max(sharp.g, sharp.b));
        float3 own = pow(sharp / max(solid, 1e-4), 0.7) * pow(1.0 - exp(-solid * finish.tint.w * 3.5), 0.8);
        color = mix(color, own, finish.frame.w);
        cover = mix(cover, 1.0 - exp(-solid * finish.tint.w * 12.0), finish.frame.w);
        day = mix(day, color, cover);
        c = mix(c, day, daylight);
    }
    // Grain hides banding.
    float grain = fract(sin(dot(in.position.xy, float2(12.9898, 78.233)) + finish.frame.y) * 43758.5453);
    return half4(half3(c + (grain - 0.5) / 110.0), 1.0h);
}
