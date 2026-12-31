//! Hand-drawn lines. A port of the parts of Rough.js 4.6.6 (MIT, © 2019 Preet
//! Shihn) that the web boards use. It draws the same random numbers in the same
//! order, so one seed gives the same strokes on the phone and on the web.

use crate::{Op, Path, Point};
use std::f64::consts::PI;

const MAX_OFFSET: f64 = 2.0;
const CURVE_STEPS: f64 = 9.0;

pub struct Pencil {
    seed: i32,
    state: i32,
    roughness: f64,
    bowing: f64,
    keep_corners: bool,
    single: bool,
}

impl Pencil {
    pub fn new(roughness: f64, seed: i32) -> Self {
        let seed = if seed == 0 { 1 } else { seed };
        Pencil { seed, state: seed, roughness, bowing: roughness, keep_corners: false, single: false }
    }

    fn random(&mut self) -> f64 {
        self.state = self.state.wrapping_mul(48271);
        f64::from(self.state & i32::MAX) / 2147483648.0
    }

    fn between(&mut self, min: f64, max: f64, gain: f64) -> f64 {
        self.roughness * gain * (self.random() * (max - min) + min)
    }

    fn off(&mut self, x: f64) -> f64 {
        self.between(-x, x, 1.0)
    }

    fn near(&mut self, p: Point, by: f64) -> Point {
        let x = p.0 + self.off(by);
        (x, p.1 + self.off(by))
    }

    fn line(&mut self, a: Point, b: Point, overlay: bool, ops: &mut Vec<Op>) {
        let length = (b.0 - a.0).hypot(b.1 - a.1);
        let gain = if length < 200.0 { 1.0 } else if length > 500.0 { 0.4 } else { -0.0016668 * length + 1.233334 };
        let mut offset = MAX_OFFSET;
        if offset * offset * 100.0 > length * length {
            offset = length / 10.0;
        }
        let diverge = 0.2 + self.random() * 0.2;
        let bow = self.bowing * MAX_OFFSET / 200.0;
        let (bx, by) = (bow * (b.1 - a.1), bow * (a.0 - b.0));
        let mid = (self.between(-bx, bx, gain), self.between(-by, by, gain));
        let reach = if overlay { offset / 2.0 } else { offset };
        let wobble = |pencil: &mut Self, p: Point| {
            let x = p.0 + pencil.between(-reach, reach, gain);
            (x, p.1 + pencil.between(-reach, reach, gain))
        };
        let start = if self.keep_corners { a } else { wobble(self, a) };
        ops.push(Op::Move(start));
        let along = |t: f64| (mid.0 + a.0 + (b.0 - a.0) * t, mid.1 + a.1 + (b.1 - a.1) * t);
        let c1 = wobble(self, along(diverge));
        let c2 = wobble(self, along(2.0 * diverge));
        let end = if self.keep_corners { b } else { wobble(self, b) };
        ops.push(Op::Cubic(c1, c2, end));
    }

    fn double_line(&mut self, a: Point, b: Point, ops: &mut Vec<Op>) {
        self.line(a, b, false, ops);
        if !self.single {
            self.line(a, b, true, ops);
        }
    }

    fn bezier(&mut self, from: Point, c1: Point, c2: Point, to: Point, ops: &mut Vec<Op>) {
        for i in 0..if self.single { 1 } else { 2 } {
            let reach = if i == 0 { MAX_OFFSET } else { MAX_OFFSET + 0.3 };
            let start = if i == 0 || self.keep_corners { from } else { self.near(from, MAX_OFFSET) };
            ops.push(Op::Move(start));
            let end = if self.keep_corners { to } else { self.near(to, reach) };
            let c1 = self.near(c1, reach);
            ops.push(Op::Cubic(c1, self.near(c2, reach), end));
        }
    }

    /// A rectangle with round corners, once around.
    fn round_rect(&mut self, w: f64, h: f64, ops: &mut Vec<Op>) {
        let c = w.min(h).min(64.0) / 8.0;
        let sides = [
            ((c, 0.0), (w - c, 0.0), (w, 0.0), (w, c)),
            ((w, c), (w, h - c), (w, h), (w - c, h)),
            ((w - c, h), (c, h), (0.0, h), (0.0, h - c)),
            ((0.0, h - c), (0.0, c), (0.0, 0.0), (c, 0.0)),
        ];
        for (a, b, corner, next) in sides {
            self.double_line(a, b, ops);
            let toward = |p: Point| (p.0 + 2.0 * (corner.0 - p.0) / 3.0, p.1 + 2.0 * (corner.1 - p.1) / 3.0);
            self.bezier(b, toward(b), toward(next), next, ops);
        }
    }

    fn ellipse(&mut self, w: f64, h: f64, step: f64, ops: &mut Vec<Op>) {
        let (cx, cy, rx, ry) = (w / 2.0, h / 2.0, w / 2.0, h / 2.0);
        let inner = self.between(0.4, 1.0, 1.0);
        let overlap = step * self.between(0.1, inner, 1.0);
        self.around((cx, cy), rx, ry, step, 1.0, overlap, ops);
        if !self.single && self.roughness != 0.0 {
            self.around((cx, cy), rx, ry, step, 1.5, 0.0, ops);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn around(&mut self, c: Point, rx: f64, ry: f64, step: f64, offset: f64, overlap: f64, ops: &mut Vec<Op>) {
        let on = |angle: f64, share: f64| (c.0 + share * rx * angle.cos(), c.1 + share * ry * angle.sin());
        let mut points = Vec::new();
        if self.roughness == 0.0 {
            let step = step / 4.0;
            points.push(on(-step, 1.0));
            let mut angle = 0.0;
            while angle <= PI * 2.0 {
                points.push(on(angle, 1.0));
                angle += step;
            }
            points.push(on(0.0, 1.0));
            points.push(on(step, 1.0));
        } else {
            let start = self.off(0.5) - PI / 2.0;
            points.push(self.near(on(start - step, 0.9), offset));
            let mut angle = start;
            while angle < PI * 2.0 + start - 0.01 {
                points.push(self.near(on(angle, 1.0), offset));
                angle += step;
            }
            points.push(self.near(on(start + PI * 2.0 + overlap * 0.5, 1.0), offset));
            points.push(self.near(on(start + overlap, 0.98), offset));
            points.push(self.near(on(start + overlap * 0.5, 0.9), offset));
        }
        smooth(&points, ops);
    }

    fn curve(&mut self, points: &[Point], offset: f64, ops: &mut Vec<Op>) {
        let mut near = Vec::with_capacity(points.len() + 2);
        near.push(self.near(points[0], offset));
        near.push(self.near(points[0], offset));
        for p in &points[1..] {
            near.push(self.near(*p, offset));
        }
        near.push(self.near(points[points.len() - 1], offset));
        smooth(&near, ops);
    }
}

/// A smooth line through the points; the first and last only give direction.
fn smooth(p: &[Point], ops: &mut Vec<Op>) {
    if p.len() < 4 {
        return;
    }
    ops.push(Op::Move(p[1]));
    for i in 1..p.len() - 2 {
        let c1 = (p[i].0 + (p[i + 1].0 - p[i - 1].0) / 6.0, p[i].1 + (p[i + 1].1 - p[i - 1].1) / 6.0);
        let c2 = (p[i + 1].0 + (p[i].0 - p[i + 2].0) / 6.0, p[i + 1].1 + (p[i].1 - p[i + 2].1) / 6.0);
        ops.push(Op::Cubic(c1, c2, p[i + 1]));
    }
}

#[derive(Clone, Copy, PartialEq)]
pub enum Shape {
    Rectangle,
    Ellipse,
    Diamond,
}

/// The fill first, then the outline over it.
pub fn shape(kind: Shape, w: f64, h: f64, roughness: f64, seed: i32, filled: bool) -> Vec<Path> {
    let mut pencil = Pencil::new(roughness, seed);
    pencil.keep_corners = roughness < 1.0;
    let (mut outline, mut fill) = (Vec::new(), Vec::new());
    match kind {
        Shape::Rectangle => {
            pencil.round_rect(w, h, &mut outline);
            if filled {
                // Rough.js draws it once, rougher, and joins the parts to one area.
                pencil.single = true;
                pencil.roughness = if roughness > 0.0 { roughness + 0.8 } else { 0.0 };
                pencil.round_rect(w, h, &mut fill);
                let mut first = true;
                fill.retain(|op| !matches!(op, Op::Move(_)) || std::mem::take(&mut first));
            }
        }
        Shape::Diamond => {
            let corners = [(w / 2.0, 0.0), (w, h / 2.0), (w / 2.0, h), (0.0, h / 2.0)];
            for i in 0..4 {
                pencil.double_line(corners[i], corners[(i + 1) % 4], &mut outline);
            }
            if filled {
                for (i, corner) in corners.into_iter().enumerate() {
                    let p = pencil.near(corner, MAX_OFFSET);
                    fill.push(if i == 0 { Op::Move(p) } else { Op::Line(p) });
                }
            }
        }
        Shape::Ellipse => {
            let around = (PI * 2.0 * (((w / 2.0).powi(2) + (h / 2.0).powi(2)) / 2.0).sqrt()).sqrt();
            let step = PI * 2.0 / CURVE_STEPS.max(CURVE_STEPS / 200f64.sqrt() * around).ceil();
            pencil.random(); // Rough.js varies both radii here, by nothing at this setting
            pencil.random();
            pencil.ellipse(w, h, step, &mut outline);
            if filled {
                pencil.ellipse(w, h, step, &mut fill);
            }
        }
    }
    let mut paths = Vec::new();
    if filled {
        paths.push(Path { fill: true, ops: fill });
    }
    paths.push(Path { fill: false, ops: outline });
    paths
}

/// A line through its points, with a head at the end when it is an arrow.
pub fn line(points: &[Point], arrow: bool, width: f64, roughness: f64, seed: i32) -> Vec<Path> {
    let n = points.len();
    if n < 2 {
        return Vec::new();
    }
    let mut ops = Vec::new();
    let mut pencil = Pencil::new(roughness, seed);
    if n > 2 {
        pencil.curve(points, 1.0 + roughness * 0.2, &mut ops);
        Pencil::new(roughness, pencil.seed.wrapping_add(1)).curve(points, 1.5 * (1.0 + roughness * 0.22), &mut ops);
    } else {
        pencil.double_line(points[0], points[1], &mut ops);
    }
    let mut paths = vec![Path { fill: false, ops }];
    if arrow {
        let (end, before) = (points[n - 1], points[n - 2]);
        let (dx, dy) = (end.0 - before.0, end.1 - before.1);
        let (angle, length) = (dy.atan2(dx), (12.0 + width * 3.0).min(dx.hypot(dy) * 0.6));
        let side = |turn: f64| (end.0 - length * (angle + turn).cos(), end.1 - length * (angle + turn).sin());
        let mut pencil = Pencil::new(roughness.min(0.6), seed);
        pencil.bowing = roughness;
        let mut head = Vec::new();
        pencil.double_line(side(0.45), end, &mut head);
        pencil.double_line(end, side(-0.45), &mut head);
        paths.push(Path { fill: false, ops: head });
    }
    paths
}
