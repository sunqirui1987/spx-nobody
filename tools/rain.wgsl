// World-space rain and the top surface of the deformed bust.
const rainArea = vec2f(.51, .49);
const rainMapTop = .46;
const rainMapRange = .80;
const rainFloor = -.252;
const rainFalling = 1.;
const rainBead = 2.;
const rainDetached = 3.;
const rainRipple = 4.;
const rainImpact = 5.;
const rainFragments = 4u;

struct RainDrop { position: vec4f, motion: vec4f }
@group(0) @binding(60) var rainHeight: texture_depth_2d;
@group(0) @binding(61) var<storage, read_write> rainState: array<RainDrop>;
@group(0) @binding(62) var<storage, read> rainDrops: array<RainDrop>;

@vertex fn rainDepth(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = points[i].p.xyz;
    return vec4f(p.xz / rainArea, (rainMapTop - p.y) / rainMapRange, 1.);
}

fn rainCell(p: vec2f) -> vec2i {
    let uv = .5 + .5 * p / rainArea * vec2f(1, -1);
    return vec2i(floor(uv * vec2f(textureDimensions(rainHeight))));
}

fn rainSurface(cell: vec2i) -> f32 {
    if (any(cell < vec2i(0)) || any(cell >= vec2i(textureDimensions(rainHeight)))) {
        return rainFloor;
    }
    return max(rainFloor, rainMapTop - textureLoad(rainHeight, cell, 0) * rainMapRange);
}

fn rainNormal(cell: vec2i, height: f32) -> vec3f {
    let left = rainSurface(cell - vec2i(1, 0));
    let right = rainSurface(cell + vec2i(1, 0));
    let front = rainSurface(cell - vec2i(0, 1));
    let back = rainSurface(cell + vec2i(0, 1));
    let dx = select(height, right, right > rainFloor) - select(height, left, left > rainFloor);
    let dz = select(height, front, front > rainFloor) - select(height, back, back > rainFloor);
    let span = 4. * rainArea / vec2f(textureDimensions(rainHeight));
    return normalize(vec3f(-dx / span.x, 1., -dz / span.y));
}

fn rainDiameter(id: u32) -> f32 {
    return .38 - .82 * log(max(.029, 1. - random(vec2f(f32(id), 52.))));
}

fn rainTerminalSpeed(mm: f32) -> f32 {
    return max(1., 9.65 - 10.3 * exp(-.6 * mm));
}

fn rainWind(p: vec3f) -> vec2f {
    let t = f.key.w;
    let gust = sin(t * .84 + p.z * 4.) + .46 * sin(t * 2.37 - p.y * 9.);
    return vec2f(.30 + .17 * gust, -.073 + .11 * sin(t * 1.47 + p.x * 9.));
}

fn spawnRain(seed: vec2f, mm: f32, spread: bool) -> RainDrop {
    let x = (random(seed + 2.) - .5) * .97;
    let z = (random(seed + 7.) - .5) * .91 + .025;
    let ceiling = .29 + .16 * random(seed + 13.);
    let height = rainSurface(rainCell(vec2f(x, z)));
    let y = select(ceiling, mix(height + .006, ceiling, random(seed + 19.)), spread);
    let p = vec3f(x, y, z);
    let drift = rainWind(p) + .08 * (vec2f(random(seed + 17.), random(seed + 31.)) - .5);
    return RainDrop(vec4f(p, rainFalling), vec4f(drift.x, -rainTerminalSpeed(mm), drift.y, 0.));
}

// Check along the drop's swept path, including at low frame rates or in gusts.
fn rainContact(old: vec3f, p: vec3f) -> vec4f {
    var above = old;
    for (var i = 1.; i <= 4.; i += 1.) {
        let test = mix(old, p, i * .25);
        let h = rainSurface(rainCell(test.xz));
        if (test.y <= h && above.y >= h - .007) {
            let t = clamp((above.y - h) / max(.00001, above.y - test.y), 0., 1.);
            let xz = mix(above.xz, test.xz, t);
            let refined = rainSurface(rainCell(xz));
            if (abs(h - refined) < .012) {
                return vec4f(xz.x, h, xz.y, t);
            }
            return vec4f(test.x, h, test.z, t);
        }
        above = test;
    }
    return vec4f(p, -1.);
}

@compute @workgroup_size(64) fn stepRain(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if (i >= arrayLength(&rainState)) { return; }

    let dt = min(.05, f.extra.x);
    let seed = vec2f(f32(i), f.key.w * 11.);
    let mm = rainDiameter(i);
    var drop = rainState[i];
    if (f.eyeL.w >= 2. || drop.position.w == 0.) {
        if (f.eyeL.w >= 1.) { rainState[i] = spawnRain(seed, mm, f.eyeL.w >= 2.); }
        return;
    }

    let old = drop.position.xyz;
    let state = drop.position.w;
    var age = drop.motion.w + dt;
    var p = old;
    var v = drop.motion.xyz;
    var next = state;

    if (state == rainRipple) {
        if (age >= .18 + .06 * mm) { next = 0.; }
    } else if (state == rainImpact) {
        if (age >= .14) {
            next = rainBead;
            age = 0.;
        }
    } else if (state == rainBead) {
        let cell = rainCell(old.xz);
        let height = rainSurface(cell);
        let n = rainNormal(cell, height);
        let roll = smoothstep(.12, .46, age) * (.032 + .031 * mm);
        let downhill = n.xz * max(.20, n.y);
        let xz = old.xz + dt * roll * downhill;
        let newHeight = rainSurface(rainCell(xz));
        if (newHeight <= rainFloor || abs(newHeight - old.y) > .015 || age > .48 + mm * .44) {
            next = rainDetached;
            age = 0.;
            v = vec3f(n.x * .10, -.21, n.z * .10);
            p += n * .002;
        } else {
            let restHeight = mix(old.y, newHeight + .00085, min(1., dt * 48.));
            p = vec3f(xz.x, restHeight, xz.y);
        }
    } else {
        let drag = 1. - exp(-dt * 4.);
        if (state == rainFalling) {
            let drift = mix(v.xz, rainWind(p), drag);
            v = vec3f(drift.x, -rainTerminalSpeed(mm), drift.y);
        } else {
            v.y -= dt * 9.81;
        }
        p += v * dt;
        let hit = rainContact(old, p);
        if (hit.w >= 0. || p.y <= rainFloor) {
            age = 0.;
            if (hit.y > rainFloor && hit.w >= 0.) {
                p = hit.xyz;
                v = rainNormal(rainCell(p.xz), p.y);
                p += v * .00085;
                next = select(0., rainImpact, state == rainFalling);
            } else {
                p = vec3f(hit.x, rainFloor + .0007, hit.z);
                v = vec3f(0, 1, 0);
                next = rainRipple;
            }
        } else if (state == rainDetached && age > .40) {
            next = 0.;
        }
    }

    rainState[i] = RainDrop(vec4f(p, next), vec4f(v, age));
}

// Deposit only on visible skin that agrees with the collision point's depth.
@compute @workgroup_size(64) fn rainWetContact(@builtin(global_invocation_id) id: vec3u) {
    if (id.x >= arrayLength(&rainDrops)) { return; }
    let drop = rainDrops[id.x];
    if (drop.position.w != rainImpact || drop.motion.w > .0001) { return; }
    let p = drop.position.xyz;
    let coord = vec2i(pixel(p).xy);
    let dim = vec2i(textureDimensions(occlusion));
    if (any(coord < vec2i(0)) || any(coord >= dim)) { return; }
    let depth = dot(p - vec3f(-.004, -.018, .03), f.back.xyz);
    if (abs(surfaceDepth(coord) - depth) > .004) { return; }
    let uv = textureLoad(faceUV, coord, 0).xy;
    if (uv.x <= 0.) { return; }
    let cell = wetCell(uv);
    let mm = rainDiameter(id.x);
    atomicAdd(&deposits[cell], u32(190. + 210. * mm * mm));
}

struct RainPaint {
    @builtin(position) pos: vec4f,
    @location(0) uv: vec2f,
    @location(1) @interpolate(flat) state: f32,
    @location(2) @interpolate(flat) opacity: f32,
    @location(3) @interpolate(flat) softness: f32,
    @location(4) @interpolate(flat) radiance: f32,
}

@vertex fn rainVertex(@builtin(vertex_index) i: u32, @builtin(instance_index) instance: u32) -> RainPaint {
    let count = arrayLength(&rainDrops);
    let id = instance % count;
    let fragment = instance / count;
    let drop = rainDrops[id];
    let state = drop.position.w;
    let p = drop.position.xyz;
    let age = drop.motion.w;
    let q = corner(i);
    let mm = rainDiameter(id);
    var paint = RainPaint(vec4f(2, 2, 2, 1), q, state, 0., 0., 0.);

    if (fragment > 0u) {
        let floorHit = state == rainRipple;
        let seed = random(vec2f(f32(id), f32(fragment) * 31.));
        if ((state != rainImpact && !floorHit) || age > .145 || mm < .7 + seed * .32) {
            return paint;
        }
        let n = drop.motion.xyz;
        let axis = select(vec3f(0, 0, 1), vec3f(1, 0, 0), abs(n.z) > .9);
        let right = normalize(cross(n, axis));
        let bitangent = cross(n, right);
        let angle = 6.283185 * (f32(fragment) / f32(rainFragments) + seed * .23);
        let spread = right * cos(angle) + bitangent * sin(angle);
        let v = n * (.18 + .40 * seed) + spread * (.22 + .29 * seed);
        let s = p + v * age - vec3f(0, 4.905 * age * age, 0);
        if (s.y <= rainFloor) { return paint; }
        let r = (.00022 + .00022 * mm) * (.85 + .35 * seed);
        paint.pos = project(s + r * (q.x * f.right.xyz + q.y * f.up.xyz));
        paint.state = rainDetached;
        paint.opacity = (1. - smoothstep(.045, .145, age)) * .86;
        paint.radiance = .78 + .24 * seed;
        return paint;
    }

    if (state == rainFalling) {
        let start = project(p);
        let depth = dot(p - vec3f(-.004, -.018, .03), f.back.xyz);
        let blur = smoothstep(.055, .48, abs(depth));
        let seed = random(vec2f(f32(id), 77.));
        // Exposure trail and circle of confusion, both projected at the drop depth.
        let shutter = .0034 + .0028 * seed + .0012 * blur;
        let end = project(p - drop.motion.xyz * shutter);
        let tangent = (end.xy / end.w - start.xy / start.w) * f.size.zw;
        let side = normalize(vec2f(-tangent.y, tangent.x) + vec2f(.00001, 0));
        let focusWidth = .22 + .52 * mm * f.back.w / start.w;
        let width = max(.55, focusWidth + blur * (1.1 + .9 * mm + 1.1 * max(0., depth)));
        let clip = select(start, end, q.y > 0.);
        paint.pos = vec4f(clip.xy + q.x * side * width * clip.w / f.size.zw, clip.zw);
        let toCamera = normalize(1.5 * f.back.xyz + vec3f(-.004, -.018, .03) - p);
        let scattering = pow(max(0., dot(toCamera, -f.rim.xyz)), 3.);
        let keyCone = exp(-sq((p.xz - vec2f(-.10, -.02)) / vec2f(.36, .48)));
        paint.opacity = min(.72, (.21 + .15 * mm + .24 * scattering) * sqrt(focusWidth / width));
        paint.radiance = .52 + .42 * keyCone + .23 * scattering + .13 * seed;
        paint.softness = blur;
    } else if (state == rainRipple) {
        let radius = .0018 + (.042 + .015 * mm) * age;
        paint.pos = project(p + vec3f(q.x * radius, 0, q.y * radius));
        paint.opacity = (.23 + mm * .11) * (1. - smoothstep(.015, .18 + .06 * mm, age));
        paint.radiance = .74;
        paint.softness = age;
    } else if (state > 0.) {
        let r = .00034 + .00053 * mm;
        let stretch = select(1.25, 1.2 + .7 * smoothstep(.1, .60, age), state == rainBead);
        paint.pos = project(p + r * (q.x * f.right.xyz + q.y * stretch * f.up.xyz));
        paint.pos.z -= .00020;
        paint.opacity = select(.91, .70, state == rainImpact);
        paint.radiance = 1.;
    }
    return paint;
}

@fragment fn rainPixel(a: RainPaint) -> @location(0) vec4f {
    if (a.state == rainFalling) {
        let x = a.uv.x;
        let beam = exp(-x * x * mix(6.4, 3.6, a.softness)) * (1. - smoothstep(.72, 1., abs(x)));
        let tip = smoothstep(-1., -.56, a.uv.y);
        let tail = pow(max(0., .5 - .5 * a.uv.y), .85 + .6 * a.softness);
        let glint = .80 + .20 * exp(-sq(vec2f(x * 4., (a.uv.y + .61) * 5.)));
        return vec4f(vec3f(.84, .90, .96) * a.radiance * glint, beam * tip * tail * a.opacity);
    }
    let rr = dot(a.uv, a.uv);
    if (a.state == rainRipple) {
        let r = sqrt(rr);
        let outer = exp(-sq(vec2f((r - .83) * 14., 0)));
        let inner = exp(-sq(vec2f((r - .60) * 18., 0))) * smoothstep(.025, .10, a.softness);
        let light = .41 + .59 * abs(a.uv.y);
        return vec4f(vec3f(.56, .62, .67) * a.radiance, (outer + inner * .32) * light * a.opacity);
    }
    let n = normalize(f.right.xyz * a.uv.x + f.up.xyz * a.uv.y + f.back.xyz * sqrt(max(0., 1. - rr)));
    let fresnel = .021 + .979 * pow(1. - max(0., dot(n, f.back.xyz)), 4.);
    let key = pow(max(0., dot(n, normalize(f.back.xyz + f.key.xyz))), 22.);
    let rim = pow(max(0., dot(n, normalize(f.back.xyz + f.rim.xyz))), 13.);
    let coverage = 1. - smoothstep(.62, 1., rr);
    let light = vec3f(.25, .29, .32) * fresnel + vec3f(.98, .955, .91) * key + vec3f(.58, .72, .84) * rim;
    return vec4f(light * a.radiance, coverage * a.opacity * (.28 + .64 * max(fresnel, max(key, rim))));
}
