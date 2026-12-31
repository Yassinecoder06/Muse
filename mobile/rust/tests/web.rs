use muse_draw::{Point, flat, pen, rough, stroke};
use rough::Shape::{Diamond, Ellipse, Rectangle};
use stroke::Guess;

/// The phone draws exactly what the web draws (web_cases.mjs).
#[test]
fn same_lines_as_the_web() {
    let cases = include_str!("web_cases.txt");
    assert!(cases.lines().count() > 100);
    for case in cases.lines() {
        let (input, wanted) = case.split_once(" = ").unwrap();
        let (kind, n) = input.split_once(' ').unwrap();
        let n: Vec<f64> = n.split(' ').map(|x| x.parse().unwrap()).collect();
        let wanted: Vec<f64> = wanted.split(' ').map(|x| x.parse().unwrap()).collect();
        let points = |from: usize| n[from..].chunks(2).map(|p| (p[0], p[1])).collect::<Vec<Point>>();
        let drawn = match kind {
            "shape" => flat(&rough::shape([Rectangle, Ellipse, Diamond][n[0] as usize], n[1], n[2], n[3], n[4] as i32, n[5] == 1.0)),
            "line" => flat(&rough::line(&points(4), n[0] == 1.0, n[1], n[2], n[3] as i32)),
            _ => pen::outline(&points(1), n[0] * 2.2).into_iter().flat_map(|p| [p.0, p.1]).collect(),
        };
        assert_eq!(drawn.len(), wanted.len(), "{input}");
        for (i, (a, b)) in drawn.iter().zip(&wanted).enumerate() {
            assert!((a - b).abs() < 1e-6, "{input}: number {i} is {a}, not {b}");
        }
    }
}

fn around(corners: &[Point]) -> Vec<Point> {
    let mut out = Vec::new();
    for (i, a) in corners.iter().enumerate() {
        let b = corners[(i + 1) % corners.len()];
        // A little unsteady, and not quite closed.
        out.extend((0..20).map(|t| f64::from(t) / 20.0).map(|t| (a.0 + (b.0 - a.0) * t + (t * 40.0).sin() * 2.0, a.1 + (b.1 - a.1) * t + (t * 33.0).cos() * 2.0)));
    }
    out.truncate(out.len() - 2);
    out
}

#[test]
fn a_held_stroke_becomes_what_it_looks_like() {
    assert_eq!(stroke::guess(&around(&[(0.0, 0.0), (200.0, 5.0), (198.0, 120.0), (3.0, 118.0)])), Guess::Rectangle);
    assert_eq!(stroke::guess(&around(&[(100.0, 0.0), (200.0, 80.0), (100.0, 160.0), (0.0, 80.0)])), Guess::Diamond);
    let circle: Vec<Point> = (0..60).map(|i| f64::from(i) / 9.6).map(|a| (90.0 * a.cos(), 70.0 * a.sin())).collect();
    assert_eq!(stroke::guess(&circle), Guess::Ellipse);
    let line: Vec<Point> = (0..40).map(|i| (f64::from(i) * 5.0, (f64::from(i) / 4.0).sin() * 4.0)).collect();
    assert_eq!(stroke::guess(&line), Guess::Line);
    let wave: Vec<Point> = (0..40).map(|i| (f64::from(i) * 5.0, (f64::from(i) / 4.0).sin() * 60.0)).collect();
    assert_eq!(stroke::guess(&wave), Guess::Drawing);
    assert_eq!(stroke::guess(&[]), Guess::Drawing);
    assert_eq!(stroke::guess(&[(3.0, 3.0), (3.0, 3.0)]), Guess::Drawing);
}

#[test]
fn simplify_keeps_the_shape_with_far_fewer_points() {
    let wave: Vec<Point> = (0..400).map(|i| (f64::from(i), (f64::from(i) / 40.0).sin() * 50.0)).collect();
    let small = stroke::simplify(&wave, 0.5);
    assert!(small.len() < 60 && small.len() > 10);
    assert_eq!((small[0], small[small.len() - 1]), (wave[0], wave[399]));
}
