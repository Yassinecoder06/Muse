//! What to make of the points under a finger.

use crate::Point;

fn distance(p: Point, a: Point, b: Point) -> f64 {
    let v = (b.0 - a.0, b.1 - a.1);
    let length = v.0 * v.0 + v.1 * v.1;
    let t = if length > 0.0 { (((p.0 - a.0) * v.0 + (p.1 - a.1) * v.1) / length).clamp(0.0, 1.0) } else { 0.0 };
    (p.0 - a.0 - t * v.0).hypot(p.1 - a.1 - t * v.1)
}

/// Ramer-Douglas-Peucker: drops the points that nobody would miss.
pub fn simplify(points: &[Point], tolerance: f64) -> Vec<Point> {
    if points.len() < 3 {
        return points.to_vec();
    }
    let mut keep = vec![false; points.len()];
    keep[0] = true;
    keep[points.len() - 1] = true;
    let mut parts = vec![(0, points.len() - 1)];
    while let Some((a, b)) = parts.pop() {
        let (mut far, mut at) = (tolerance, None);
        for i in a + 1..b {
            let d = distance(points[i], points[a], points[b]);
            if d > far {
                (far, at) = (d, Some(i));
            }
        }
        if let Some(i) = at {
            keep[i] = true;
            parts.push((a, i));
            parts.push((i, b));
        }
    }
    points.iter().zip(keep).filter_map(|(p, k)| k.then_some(*p)).collect()
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Guess {
    Drawing = 0,
    Line = 1,
    Rectangle = 2,
    Ellipse = 3,
    Diamond = 4,
}

/// What a hand-drawn stroke was meant to be. A finger draws a shape faster than
/// it finds one in a menu.
pub fn guess(points: &[Point]) -> Guess {
    let (Some(first), Some(last)) = (points.first(), points.last()) else { return Guess::Drawing };
    let (mut l, mut t, mut r, mut b) = (first.0, first.1, first.0, first.1);
    for p in points {
        (l, t, r, b) = (l.min(p.0), t.min(p.1), r.max(p.0), b.max(p.1));
    }
    let (w, h) = (r - l, b - t);
    let across = w.hypot(h);
    if points.len() < 2 || across < 1.0 {
        return Guess::Drawing;
    }
    let chord = (last.0 - first.0).hypot(last.1 - first.1);
    if chord > across * 0.6 {
        let off = points.iter().map(|p| distance(*p, *first, *last)).fold(0.0, f64::max);
        return if off < chord * 0.12 { Guess::Line } else { Guess::Drawing };
    }
    if chord > across * 0.3 || w.min(h) < across * 0.12 {
        return Guess::Drawing; // not closed, or a scribble
    }
    let (mut area, mut length) = (0.0, 0.0);
    for (i, p) in points.iter().enumerate() {
        let q = points[(i + 1) % points.len()];
        area += p.0 * q.1 - q.0 * p.1;
        length += (q.0 - p.0).hypot(q.1 - p.1);
    }
    if length > (w + h) * 2.6 {
        return Guess::Drawing; // round and round
    }
    // Its share of the box around it: 1, 0.79 and 0.5 when drawn perfectly.
    match area.abs() / 2.0 / (w * h) {
        s if s > 0.88 => Guess::Rectangle,
        s if s > 0.64 => Guess::Ellipse,
        s if s > 0.4 => Guess::Diamond,
        _ => Guess::Drawing,
    }
}
