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
    var previous = old;
    for (var t = .25; t <= 1.; t += .25) {
        let test = mix(old, p, t);
        let h = rainSurface(rainCell(test.xz));
        if (test.y <= h && previous.y >= h - .007) {
            var first = t - .25;
            var last = t;
            for (var step = 0u; step < 3u; step++) {
                let sampleTime = .5 * (first + last);
                let sample = mix(old, p, sampleTime);
                if (sample.y > rainSurface(rainCell(sample.xz))) {
                    first = sampleTime;
                } else {
                    last = sampleTime;
                }
            }
            let contact = mix(old, p, last);
            return vec4f(contact.x, rainSurface(rainCell(contact.xz)), contact.z, last);
        }
        previous = test;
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
    var age = abs(drop.motion.w) + dt;
    var p = old;
    var v = drop.motion.xyz;
    var next = state;

    if (state == rainRipple) {
        if (age >= .18 + .06 * mm) { next = 0.; }
    } else if (state == rainImpact) {
        if (age >= .14) {
            let fabric = smoothstep(.105, .172, -p.y);
            let scatter = smoothstep(1.12, 2.62, mm);
            let capture = .92 - .31 * fabric - .36 * scatter + .12 * rainWetness();
            let randomCapture = random(vec2f(f32(i), 29.));
            next = select(0., rainBead, randomCapture < capture);
            age = 0.;
        }
    } else if (state == rainBead) {
        let cell = rainCell(old.xz);
        let height = rainSurface(cell);
        let n = rainNormal(cell, height);
        let roll = smoothstep(.12, .46, age) * (.018 + (.027 + .012 * rainWetness()) * mm);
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
            // A negative age marks a contact made this step for the film pass.
            age = -max(.00001, dt * (1. - clamp(hit.w, 0., 1.)));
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
    if (drop.position.w != rainImpact || drop.motion.w >= 0.) { return; }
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
    @location(5) @interpolate(flat) lens: vec2f,
}

fn rainKeyLight(p: vec3f) -> f32 {
    let q = lightSpace(p);
    let uv = q.xy * vec2f(.5, -.5) + .5;
    let dim = vec2f(textureDimensions(shadows));
    let pixelCoord = vec2i(clamp(uv * dim, vec2f(0), dim - 1.));
    let surface = textureLoad(shadows, pixelCoord, 0);
    let shadow = select(0., smoothstep(.008, .085, q.z - surface),
                        all(uv > vec2f(0)) && all(uv < vec2f(1)));
    return 1. - .58 * shadow;
}

fn rainSphere(paint: RainPaint, p: vec3f, radius: f32, stretch: f32) -> RainPaint {
    var result = paint;
    let centerClip = project(p);
    let pixelsPerMetre = 1870.12987 * f.back.w / centerClip.w / f.size.xy;
    let minimumRadius = .76 / pixelsPerMetre.y;
    let drawnRadius = max(radius, minimumRadius);
    let q = paint.uv;
    let worldOffset = drawnRadius * (q.x * f.right.xyz + q.y * stretch * f.up.xyz);
    result.pos = project(p + worldOffset);
    result.pos.z -= .00020;
    result.opacity *= pow(radius / drawnRadius, 2.);
    result.lens = min(vec2f(6.5), pixelsPerMetre * radius * vec2f(2.4, 2.4 * stretch));
    return result;
}

@vertex fn rainVertex(@builtin(vertex_index) i: u32, @builtin(instance_index) instance: u32) -> RainPaint {
    let count = arrayLength(&rainDrops);
    let id = instance % count;
    let fragment = instance / count;
    let drop = rainDrops[id];
    let state = drop.position.w;
    let p = drop.position.xyz;
    let age = abs(drop.motion.w);
    let q = corner(i);
    let mm = rainDiameter(id);
    var paint = RainPaint(vec4f(2, 2, 2, 1), q, state, 0., 0., 0., vec2f(0));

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
        let elapsed = max(0., age - .013 * seed);
        let impact = clamp(mm * .68, .56, 1.85);
        let v = impact * (n * (.18 + .42 * seed) + spread * (.18 + .34 * seed));
        let dragTime = (1. - exp(-elapsed * 5.2)) / 5.2;
        let s = p + v * dragTime - vec3f(0, 4.905 * elapsed * elapsed, 0);
        if (s.y <= rainFloor) { return paint; }
        let r = (.00015 + .00019 * mm) * (.70 + .53 * seed);
        paint.state = rainDetached;
        paint.opacity = smoothstep(0., .013, elapsed) * (1. - smoothstep(.072, .145, age)) * .94;
        paint.radiance = rainKeyLight(s);
        return rainSphere(paint, s, r, 1.);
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
        let keyCone = exp(-sq((p.xy - vec2f(-.15, .14)) / vec2f(.42, .32)));
        paint.opacity = min(.72, (.21 + .15 * mm + .24 * scattering) * sqrt(focusWidth / width));
        paint.radiance = rainKeyLight(p) * (.55 + .63 * keyCone) + .32 * scattering + .18 * seed;
        paint.softness = blur;
        paint.lens = side * vec2f(1, -1) * (focusWidth + .42 * blur) / f.size.xy;
    } else if (state == rainRipple) {
        let radius = .0018 + (.023 + .009 * mm) * sqrt(age);
        paint.pos = project(p + vec3f(q.x * radius, 0, q.y * radius));
        paint.opacity = (.17 + mm * .093) * (1. - smoothstep(.018, .18 + .06 * mm, age));
        paint.radiance = rainKeyLight(p);
        paint.softness = age;
    } else if (state > 0.) {
        let r = .00027 + .00044 * mm;
        let stretch = select(1.18, 1.16 + .61 * smoothstep(.1, .60, age), state == rainBead);
        paint.opacity = select(.98, .64, state == rainImpact);
        paint.radiance = rainKeyLight(p);
        return rainSphere(paint, p, r, stretch);
    }
    return paint;
}

fn rainScene(position: vec2f) -> vec3f {
    let dim = vec2f(textureDimensions(behind));
    let pixelCoord = vec2i(clamp(position, vec2f(0), dim - 1.));
    if (f.extra.w > 0. && textureLoad(liquidZ, pixelCoord, 0) < .999) {
        return waterColor(pixelCoord).rgb;
    }
    return textureSampleLevel(behind, filterAtlas, position / dim, 0.).rgb;
}

@fragment fn rainPixel(a: RainPaint) -> @location(0) vec4f {
    if (a.state == rainFalling) {
        let x = a.uv.x;
        let beam = exp(-x * x * mix(5.9, 3.1, a.softness)) * (1. - smoothstep(.72, 1., abs(x)));
        let tip = smoothstep(-1., -.70, a.uv.y);
        let tail = pow(max(0., .5 - .5 * a.uv.y), .78 + .6 * a.softness);
        let source = rainScene(a.pos.xy - a.lens * x * (1.6 + .9 * a.softness));
        let glint = .19 + .51 * exp(-sq(vec2f((x - .20) * 2.8, (a.uv.y + .41) * 2.05)));
        let rim = .11 * smoothstep(.17, .89, abs(x));
        let light = vec3f(.94, .96, 1.) * (glint + rim) * a.radiance;
        let color = sqrt(source * source * (1. - .14 * glint) + light * light);
        return vec4f(color, beam * tip * tail * a.opacity);
    }
    let rr = dot(a.uv, a.uv);
    if (a.state == rainRipple) {
        let r = sqrt(rr);
        let crest = exp(-sq(vec2f((r - .79) * 15., 0)));
        let trough = exp(-sq(vec2f((r - .72) * 18., 0)));
        let inner = exp(-sq(vec2f((r - .55) * 17., 0))) * smoothstep(.036, .11, a.softness);
        let light = crest * (.17 + .48 * max(0., -a.uv.y)) + inner * .09;
        let source = rainScene(a.pos.xy + a.uv * vec2f(1, -1) * (crest - trough) * 1.5);
        let color = sqrt(source * source * (1. - .23 * trough) + vec3f(.86, .91, .97) * light * light * a.radiance);
        return vec4f(color, max(crest, max(trough, inner)) * a.opacity);
    }
    let n = normalize(f.right.xyz * a.uv.x + f.up.xyz * a.uv.y + f.back.xyz * sqrt(max(0., 1. - rr)));
    let fresnel = .0204 + .9796 * pow(1. - max(0., dot(n, f.back.xyz)), 5.);
    let key = pow(max(0., dot(n, normalize(f.back.xyz + f.key.xyz))), 31.);
    let rim = pow(max(0., dot(n, normalize(f.back.xyz + f.rim.xyz))), 19.);
    let coverage = 1. - smoothstep(.46, 1., rr);
    let lensNormal = normalize(vec3f(a.uv * vec2f(1, -1), sqrt(max(0., 1. - rr))));
    let transmitted = refract(vec3f(0, 0, -1), lensNormal, 1. / 1.333);
    let offset = transmitted.xy * a.lens / max(.35, -transmitted.z);
    let source = rainScene(a.pos.xy + offset);
    let reflection = vec3f(.31, .35, .40) * fresnel + vec3f(.98, .955, .91) * key + vec3f(.52, .67, .84) * rim;
    let caustic = exp(-sq((a.uv - vec2f(.16, -.36)) * vec2f(3.8, 6.0))) * .16 * a.radiance;
    let color = sqrt(source * source * (1. - fresnel * .81) + reflection * reflection * a.radiance + vec3f(caustic * caustic));
    return vec4f(color, coverage * a.opacity);
}
