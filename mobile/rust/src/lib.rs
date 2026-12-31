//! The drawing engine of Muse's boards on the phone: hand-drawn lines, pen
//! strokes, and what a stroke was meant to be. Pure maths without dependencies;
//! Dart calls the functions at the end (lib/data/board/engine.dart).

pub mod pen;
pub mod rough;
pub mod stroke;

pub type Point = (f64, f64);

#[derive(Debug, Clone, Copy)]
pub enum Op {
    Move(Point),
    Line(Point),
    Cubic(Point, Point, Point),
    Quad(Point, Point),
    Close,
}

pub struct Path {
    pub fill: bool,
    pub ops: Vec<Op>,
}

/// Numbers for Dart: each path starts with 8 (outline) or 9 (fill), each step
/// with its own code, followed by its points.
pub fn flat(paths: &[Path]) -> Vec<f64> {
    let mut out = Vec::new();
    for path in paths {
        out.push(if path.fill { 9.0 } else { 8.0 });
        for op in &path.ops {
            match *op {
                Op::Move(a) => out.extend([0.0, a.0, a.1]),
                Op::Line(a) => out.extend([1.0, a.0, a.1]),
                Op::Cubic(a, b, c) => out.extend([2.0, a.0, a.1, b.0, b.1, c.0, c.1]),
                Op::Quad(a, b) => out.extend([3.0, a.0, a.1, b.0, b.1]),
                Op::Close => out.push(4.0),
            }
        }
    }
    out
}

/// A list that Dart reads and gives back to `muse_free`.
#[repr(C)]
pub struct Numbers {
    data: *mut f64,
    len: usize,
}

impl Numbers {
    fn give(list: Vec<f64>) -> *mut Numbers {
        let list = Box::leak(list.into_boxed_slice());
        Box::into_raw(Box::new(Numbers { data: list.as_mut_ptr(), len: list.len() }))
    }
}

/// # Safety
/// `data` points to `count` pairs of numbers, or `count` is 0.
unsafe fn points(data: *const f64, count: usize) -> Vec<Point> {
    if data.is_null() || count == 0 {
        return Vec::new();
    }
    unsafe { std::slice::from_raw_parts(data, count * 2) }.chunks_exact(2).map(|p| (p[0], p[1])).collect()
}

/// `kind`: 0 rectangle, 1 ellipse, 2 diamond.
#[unsafe(no_mangle)]
pub extern "C" fn muse_shape(kind: i32, w: f64, h: f64, roughness: f64, seed: i32, filled: bool) -> *mut Numbers {
    let kind = match kind {
        1 => rough::Shape::Ellipse,
        2 => rough::Shape::Diamond,
        _ => rough::Shape::Rectangle,
    };
    Numbers::give(flat(&rough::shape(kind, w, h, roughness, seed, filled)))
}

/// # Safety
/// `data` points to `count` pairs of numbers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn muse_line(data: *const f64, count: usize, arrow: bool, width: f64, roughness: f64, seed: i32) -> *mut Numbers {
    Numbers::give(flat(&rough::line(&unsafe { points(data, count) }, arrow, width, roughness, seed)))
}

/// # Safety
/// `data` points to `count` pairs of numbers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn muse_pen(data: *const f64, count: usize, width: f64) -> *mut Numbers {
    Numbers::give(flat(&pen::stroke(&unsafe { points(data, count) }, width)))
}

/// # Safety
/// `data` points to `count` pairs of numbers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn muse_simplify(data: *const f64, count: usize, tolerance: f64) -> *mut Numbers {
    Numbers::give(stroke::simplify(&unsafe { points(data, count) }, tolerance).into_iter().flat_map(|p| [p.0, p.1]).collect())
}

/// The number of a `stroke::Guess`.
///
/// # Safety
/// `data` points to `count` pairs of numbers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn muse_guess(data: *const f64, count: usize) -> i32 {
    stroke::guess(&unsafe { points(data, count) }) as i32
}

/// # Safety
/// `list` came from one of the functions above and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn muse_free(list: *mut Numbers) {
    unsafe {
        let list = Box::from_raw(list);
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(list.data, list.len)));
    }
}
