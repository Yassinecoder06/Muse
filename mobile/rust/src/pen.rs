//! Pen strokes: the outline of a line that gets thinner when you move faster.
//! A port of perfect-freehand 1.2.3 (MIT, © 2021 Stephen Ruiz Ltd) with the
//! settings of the web boards.

use crate::{Op, Path, Point};
use std::f64::consts::PI;

const THINNING: f64 = 0.5;
const SMOOTHING: f64 = 0.6;
const STREAMLINE: f64 = 0.35;
const RATE: f64 = 0.275;
const TURN: f64 = PI + 0.0001;

fn add(a: Point, b: Point) -> Point {
    (a.0 + b.0, a.1 + b.1)
}
fn sub(a: Point, b: Point) -> Point {
    (a.0 - b.0, a.1 - b.1)
}
fn mul(a: Point, n: f64) -> Point {
    (a.0 * n, a.1 * n)
}
fn mix(a: Point, b: Point, t: f64) -> Point {
    add(a, mul(sub(b, a), t))
}
fn side(a: Point) -> Point {
    (a.1, -a.0)
}
fn dot(a: Point, b: Point) -> f64 {
    a.0 * b.0 + a.1 * b.1
}
fn unit(a: Point) -> Point {
    let n = a.0.hypot(a.1);
    if n == 0.0 { (0.0, 0.0) } else { (a.0 / n, a.1 / n) }
}
fn turn(a: Point, c: Point, r: f64) -> Point {
    let (s, k) = r.sin_cos();
    let p = sub(a, c);
    (p.0 * k - p.1 * s + c.0, p.0 * s + p.1 * k + c.1)
}

struct Step {
    at: Point,
    pressure: f64,
    toward: Point,
    distance: f64,
    run: f64,
}

fn steps(input: &[Point], size: f64) -> Vec<Step> {
    let mut points = input.to_vec();
    if points.len() == 2 {
        let last = points.pop().unwrap_or_default();
        for i in 1..5 {
            points.push(mix(points[0], last, f64::from(i) / 4.0));
        }
    }
    if points.len() == 1 {
        points.push(add(points[0], (1.0, 1.0)));
    }
    let follow = 0.15 + (1.0 - STREAMLINE) * 0.85;
    let mut out = vec![Step { at: points[0], pressure: 0.25, toward: (1.0, 1.0), distance: 0.0, run: 0.0 }];
    let (mut started, mut run, mut before) = (false, 0.0, points[0]);
    let last = points.len() - 1;
    for (i, p) in points.iter().enumerate().skip(1) {
        let at = mix(before, *p, follow);
        if at == before {
            continue;
        }
        let distance = (at.0 - before.0).hypot(at.1 - before.1);
        run += distance;
        if i < last && !started {
            if run < size {
                continue;
            }
            started = true;
        }
        out.push(Step { at, pressure: 0.5, toward: unit(sub(before, at)), distance, run });
        before = at;
    }
    out[0].toward = out.get(1).map_or((0.0, 0.0), |s| s.toward);
    out
}

fn press(before: f64, distance: f64, size: f64) -> f64 {
    let speed = (distance / size).min(1.0);
    (before + ((1.0 - speed).min(1.0) - before) * (speed * RATE)).min(1.0)
}
fn radius(size: f64, pressure: f64) -> f64 {
    size * (0.5 - THINNING * (0.5 - pressure))
}

pub fn outline(input: &[Point], size: f64) -> Vec<Point> {
    if input.is_empty() || size <= 0.0 {
        return Vec::new();
    }
    let steps = steps(input, size);
    let last = steps.len() - 1;
    let total = steps[last].run;
    let gap = (size * SMOOTHING).powi(2);
    let mut pressure = steps.iter().take(10).fold(steps[0].pressure, |sum, s| (sum + press(sum, s.distance, size)) / 2.0);
    let mut r = radius(size, steps[last].pressure);
    let mut first_r = None;
    let (mut left, mut right): (Vec<Point>, Vec<Point>) = (Vec::new(), Vec::new());
    let mut before = steps[0].toward;
    let (mut l, mut rr) = (steps[0].at, steps[0].at);
    let mut corner = false;
    let far = |a: Point, b: Point| (a.0 - b.0).powi(2) + (a.1 - b.1).powi(2) > gap;
    for (i, s) in steps.iter().enumerate() {
        if i < last && total - s.run < 3.0 {
            continue;
        }
        let now = press(pressure, s.distance, size);
        r = radius(size, now);
        first_r.get_or_insert(r);
        r = r.max(0.01);
        let next = if i == last { s.toward } else { steps[i + 1].toward };
        let ahead = if i == last { 1.0 } else { dot(s.toward, next) };
        let sharp = dot(s.toward, before) < 0.0 && !corner;
        if sharp || ahead < 0.0 {
            let across = mul(side(before), r);
            let mut t = 0.0;
            while t <= 1.0 {
                l = turn(sub(s.at, across), s.at, TURN * t);
                left.push(l);
                rr = turn(add(s.at, across), s.at, TURN * -t);
                right.push(rr);
                t += 1.0 / 13.0;
            }
            corner = ahead < 0.0;
            continue;
        }
        corner = false;
        if i == last {
            let across = mul(side(s.toward), r);
            left.push(sub(s.at, across));
            right.push(add(s.at, across));
            continue;
        }
        let across = mul(side(mix(next, s.toward, ahead)), r);
        let p = sub(s.at, across);
        if i <= 1 || far(l, p) {
            left.push(p);
            l = p;
        }
        let p = add(s.at, across);
        if i <= 1 || far(rr, p) {
            right.push(p);
            rr = p;
        }
        pressure = now;
        before = s.toward;
    }
    let start = steps[0].at;
    if steps.len() == 1 {
        let r = first_r.unwrap_or(r);
        let from = add(start, mul(unit(side(sub(start, add(start, (1.0, 1.0))))), -r));
        return (1..=13).map(|i| turn(from, start, TURN * 2.0 * f64::from(i) / 13.0)).collect();
    }
    let mut head = Vec::new();
    if let Some(p) = right.first() {
        let mut t = 1.0 / 13.0;
        while t <= 1.0 {
            head.push(turn(*p, start, TURN * t));
            t += 1.0 / 13.0;
        }
    }
    let end = steps[last].at;
    let from = add(end, mul(side(mul(steps[last].toward, -1.0)), r));
    let mut t = 1.0 / 29.0;
    while t < 1.0 {
        left.push(turn(from, end, TURN * 3.0 * t));
        t += 1.0 / 29.0;
    }
    left.extend(right.into_iter().rev());
    left.extend(head);
    left
}

/// The outline with rounded joints, as one area to fill.
pub fn stroke(points: &[Point], width: f64) -> Vec<Path> {
    let o = outline(points, width * 2.2);
    if o.is_empty() {
        return Vec::new();
    }
    let n = o.len();
    let mid = |i: usize| mix(o[i % n], o[(i + 1) % n], 0.5);
    let mut ops = vec![Op::Move(mid(0))];
    ops.extend((1..n).map(|i| Op::Quad(o[i], mid(i))));
    ops.push(Op::Close);
    vec![Path { fill: true, ops }]
}
