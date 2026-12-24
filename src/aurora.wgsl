struct Uniforms {
    res: vec2f,
    time: f32,
    seed: f32,
    fade: f32,
    // How fast the curtains move; 1 is as designed.
    pace: f32,
    // Seconds from one shooting star to the next; 0 for none.
    shooting: f32,
    // Which of `PALETTES` colors the lights.
    palette: u32,
}

@group(0) @binding(0) var<uniform> u: Uniforms;

struct Palette {
    low: vec3f,
    mid: vec3f,
    high: vec3f,
    fringe: vec3f,
    haze: vec3f,
    snow: vec3f,
}

// In the order `options::PALETTES` names them.
const PALETTES = array<Palette, 4>(
    // Green and violet
    Palette(vec3f(0.10, 1.0, 0.46), vec3f(0.05, 0.55, 0.62), vec3f(0.46, 0.14, 0.62),
        vec3f(0.75, 0.30, 0.55), vec3f(0.008, 0.055, 0.040), vec3f(0.045, 0.105, 0.115)),
    // Rose and crimson
    Palette(vec3f(1.0, 0.25, 0.42), vec3f(0.72, 0.08, 0.28), vec3f(0.36, 0.08, 0.50),
        vec3f(1.0, 0.62, 0.40), vec3f(0.050, 0.012, 0.028), vec3f(0.115, 0.060, 0.085)),
    // Ice blue
    Palette(vec3f(0.30, 0.82, 1.0), vec3f(0.10, 0.40, 0.90), vec3f(0.30, 0.20, 0.75),
        vec3f(0.80, 0.90, 1.0), vec3f(0.010, 0.035, 0.065), vec3f(0.060, 0.095, 0.140)),
    // Emerald and gold
    Palette(vec3f(0.12, 0.95, 0.30), vec3f(0.55, 0.80, 0.12), vec3f(0.85, 0.52, 0.10),
        vec3f(1.0, 0.82, 0.35), vec3f(0.022, 0.050, 0.014), vec3f(0.070, 0.105, 0.070)),
);

@vertex
fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

fn hash(n: f32) -> f32 {
    var x = bitcast<u32>(n + 1.5);
    x = (x ^ (x >> 16u)) * 0x45d9f3bu;
    x = (x ^ (x >> 16u)) * 0x45d9f3bu;
    x = x ^ (x >> 16u);
    return f32(x >> 8u) / 16777216.0;
}

fn hash2(a: f32, b: f32) -> f32 {
    return hash(a + hash(b) * 4099.0);
}

// Smooth 1D value noise.
fn noise(x: f32) -> f32 {
    let i = floor(x);
    let f = x - i;
    return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

const WATERLINE = 0.27;
/// The shore drifts by, so no edge stays on the same pixels.
const PAN = 0.006;

fn noise2(p: vec2f) -> f32 {
    let i = floor(p);
    let f = smoothstep(vec2f(0.0), vec2f(1.0), p - i);
    return mix(mix(hash2(i.x, i.y), hash2(i.x + 1.0, i.y), f.x),
               mix(hash2(i.x, i.y + 1.0), hash2(i.x + 1.0, i.y + 1.0), f.x), f.y);
}

fn fbm(p: vec2f) -> f32 {
    return noise2(p) * 0.55 + noise2(p * 2.1 + 17.0) * 0.3 + noise2(p * 4.3 + 41.0) * 0.15;
}

// One hanging curtain: a sharp wavy lower hem with rays fading upwards.
fn curtain(p: vec2f, k: f32) -> vec3f {
    let t = u.time * u.pace + u.seed * 3.0;
    let x = p.x + k * 1.7;
    // The whole sheet folds and wanders.
    let fold = fbm(vec2f(x * 0.9 + t * 0.018, t * 0.025 + k * 9.0));
    let wx = x + (fold - 0.5) * 1.4;
    let hem = 0.46 + 0.11 * k + 0.30 * (fbm(vec2f(wx * 1.1 - t * 0.012, k * 5.0 + t * 0.01)) - 0.5);
    let h = p.y - hem;
    if (h < -0.12) {
        return vec3f(0.0);
    }
    // Rays lean a little and shimmer along the sheet.
    let rx = wx + h * 0.12;
    let fine = noise2(vec2f(rx * 38.0 + t * 0.35, t * 0.22 + k * 3.0));
    let broad = noise2(vec2f(rx * 11.0 - t * 0.12, t * 0.09 + k * 7.0));
    let rays = 0.25 + 1.1 * broad * broad + 0.55 * fine * broad;
    let reach = 0.07 + 0.24 * fbm(vec2f(rx * 4.0 + t * 0.03, k));
    let ragged = h + (fine - 0.5) * 0.045 + (broad - 0.5) * 0.04;
    let shape = smoothstep(-0.045, 0.045, ragged) * exp(-max(h, 0.0) / reach);
    // Some stretches are bright, others barely there, and this moves.
    let bright = smoothstep(0.32, 0.68, fbm(vec2f(x * 0.8 - t * 0.022, t * 0.03 + k * 13.0)));

    let tint = PALETTES[u.palette];
    var col = mix(tint.low, tint.mid, smoothstep(0.02, 0.14, h));
    col = mix(col, tint.high, smoothstep(0.11, 0.30, h));
    // A rosy fringe under the brightest hems.
    col = mix(mix(col, tint.fringe, 0.6), col, smoothstep(-0.02, 0.03, ragged));
    return col * shape * rays * bright * (0.95 - 0.18 * k);
}

fn stars(p: vec2f) -> vec3f {
    var col = vec3f(0.0);
    for (var layer = 0; layer < 2; layer++) {
        let n = 70.0 + 80.0 * f32(layer);
        let q = vec2f(p.x + u.time * 0.0012, p.y) * n;
        let cell = floor(q);
        let h = hash2(cell.x, cell.y + f32(layer) * 211.0);
        if (h > 0.975) {
            let c = 0.25 + 0.5 * vec2f(hash(h * 991.0), hash(h * 577.0));
            let twinkle = 0.7 + 0.3 * sin(u.time * (0.8 + 2.0 * hash(h * 71.0)) + h * 900.0);
            let size = 0.06 + 0.1 * pow(hash(h * 313.0), 3.0);
            col += vec3f(0.75, 0.8, 0.95) * smoothstep(size * 1.8, size * 0.3, length(fract(q) - c)) * twinkle;
        }
    }
    return col;
}

fn shooting_star(p: vec2f) -> f32 {
    if (u.shooting <= 0.0) {
        return 0.0;
    }
    let beat = floor(u.time / u.shooting);
    let since = u.time - beat * u.shooting;
    if (since > 0.9) {
        return 0.0;
    }
    let aspect = u.res.x / u.res.y;
    let start = vec2f((0.15 + 0.7 * hash(beat + u.seed)) * aspect, 0.82 + 0.15 * hash(beat + 5.0));
    let dir = normalize(vec2f(select(-1.0, 1.0, hash(beat + 9.0) > 0.5), -0.45));
    let head = start + dir * since * 0.55;
    let d = p - head;
    let back = clamp(-dot(d, dir), 0.0, 0.11);
    return smoothstep(0.0022, 0.0, length(d + dir * back)) * (1.0 - back / 0.11) * sin(since / 0.9 * 3.14159);
}

fn sky(p: vec2f) -> vec3f {
    var col = mix(vec3f(0.018, 0.045, 0.075), vec3f(0.003, 0.006, 0.020), smoothstep(0.25, 0.95, p.y));
    var glow = vec3f(0.0);
    for (var k = 0; k < 3; k++) {
        glow += curtain(p, f32(k));
    }
    // Soft spill of light around the curtains, pulsing slowly.
    let breath = 0.82 + 0.3 * noise(u.time * u.pace * 0.07);
    glow *= breath;
    col += PALETTES[u.palette].haze * fbm(vec2f(p.x * 1.3 - u.time * 0.01, p.y * 2.0)) * smoothstep(0.3, 0.6, p.y) * breath;
    col += stars(p) * (1.0 - clamp(glow.g * 1.4, 0.0, 0.8)) * smoothstep(0.28, 0.55, p.y);
    col += vec3f(shooting_star(p));
    // Roll off highlights so bright folds keep their colour.
    return col + (vec3f(1.0) - exp(-glow * 1.15));
}

fn pines(x: f32, size: f32) -> f32 {
    var top = 0.0;
    let i = floor(x / size);
    for (var j = -1.0; j <= 1.0; j += 1.0) {
        let c = i + j;
        let centre = (c + 0.2 + 0.6 * hash(c + 3.0)) * size;
        let h = size * (1.3 + 2.4 * hash(c)) * step(0.18, hash(c + 11.0));
        let taper = 1.0 - abs(x - centre) / (size * 0.62);
        // Jagged boughs.
        top = max(top, h * taper - fract(taper * 5.0) * size * 0.2);
    }
    return top;
}

fn ridge(x: f32, k: f32) -> f32 {
    var n = 0.0;
    var amp = 0.55;
    var f = 1.0;
    for (var i = 0; i < 5; i++) {
        n += amp * (1.0 - abs(noise(x * f + k + f32(i) * 19.0) * 2.0 - 1.0));
        amp *= 0.5;
        f *= 2.15;
    }
    return n;
}

// Land above the water: rgb plus coverage.
fn land(p: vec2f) -> vec4f {
    let sx = p.x + u.time * PAN;
    var col = vec4f(0.0);

    // Snowy peaks catching a little green light.
    let peak = WATERLINE + 0.015 + 0.17 * pow(ridge(sx * 1.35, u.seed), 2.0);
    if (p.y < peak) {
        let gully = fbm(vec2f(sx * 30.0 + (peak - p.y) * 25.0, p.y * 45.0));
        let snow = smoothstep(0.45, 0.62, gully + (p.y - WATERLINE - 0.09) * 3.5);
        col = vec4f(mix(vec3f(0.008, 0.018, 0.030), PALETTES[u.palette].snow, snow), 1.0);
    }
    let hill = WATERLINE + 0.008 + 0.055 * ridge(sx * 2.3, u.seed + 71.0) * noise(sx * 0.9 + 5.0);
    if (p.y < hill + pines(sx, 0.009)) {
        col = vec4f(0.006, 0.015, 0.020, 1.0);
    }
    // A nearer headland with taller trees, here and there.
    let near = smoothstep(0.48, 0.68, noise((p.x + u.time * PAN * 1.7) * 0.8 + 30.0));
    let nx = p.x + u.time * PAN * 1.7;
    if (near > 0.0 && p.y < WATERLINE + 0.012 * near + pines(nx, 0.022) * near) {
        col = vec4f(0.002, 0.006, 0.009, 1.0);
    }
    return col;
}

fn above(p: vec2f) -> vec3f {
    let l = land(p);
    if (l.a > 0.5) {
        return l.rgb;
    }
    return sky(p);
}

fn scene(p: vec2f) -> vec3f {
    if (p.y >= WATERLINE) {
        return above(p);
    }
    // The lake mirrors the sky, broken by slow ripples that grow towards us.
    let depth = WATERLINE - p.y;
    let q = vec2f((p.x + u.time * PAN) * 9.0, depth / (depth + 0.09) * 60.0);
    let wave = noise2(q + vec2f(u.time * 0.12, -u.time * 0.45)) - 0.5;
    let fine = noise2(q * vec2f(4.0, 2.3) - vec2f(u.time * 0.3, u.time * 0.8)) - 0.5;
    let bend = (wave + fine * 0.5) * (0.004 + depth * 0.11);
    let m = vec2f(p.x + bend * 0.6, WATERLINE + depth * 1.25 + bend);
    var col = above(m) + above(m + vec2f(0.0, 0.012 + depth * 0.12));
    col *= 0.5 * (0.72 - depth * 0.9);
    col += vec3f(0.004, 0.012, 0.018);
    col *= 1.0 + fine * 0.3;
    return col;
}

// p: y runs 0 (bottom) to 1 (top), x runs 0 to the aspect ratio.
@fragment
fn fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let p = vec2f(pos.x, u.res.y - pos.y) / u.res.y;
    var col = scene(p);
    col += (fract(52.9829189 * fract(dot(pos.xy, vec2f(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    return vec4f(col * u.fade, 1.0);
}
