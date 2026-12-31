use magnus::{Error, RArray, Ruby};
use std::collections::HashMap;
use std::sync::{Arc, OnceLock, RwLock};

struct SpriteCoverage {
    width: f64,
    height: f64,
    visible: Option<[f64; 4]>,
    opaque: Option<[f64; 4]>,
    opaque_bounds: Option<[f64; 4]>,
    nonzero: Vec<u32>,
    nonopaque: Vec<u32>,
}

fn sprite_coverage(path: &str) -> Result<Arc<SpriteCoverage>, String> {
    static CACHE: OnceLock<RwLock<HashMap<String, Arc<SpriteCoverage>>>> = OnceLock::new();
    let cache_ref = CACHE.get_or_init(|| RwLock::new(HashMap::new()));
    if let Ok(cache) = cache_ref.read() {
        if let Some(coverage) = cache.get(path) {
            return Ok(Arc::clone(coverage));
        }
    }
    let coverage = load_sprite_coverage(path)?;
    let mut cache = cache_ref.write().map_err(|_| "sprite coverage cache poisoned".to_owned())?;
    if let Some(existing) = cache.get(path) {
        return Ok(Arc::clone(existing));
    }
    cache.insert(path.to_owned(), Arc::clone(&coverage));
    Ok(coverage)
}

fn load_sprite_coverage(path: &str) -> Result<Arc<SpriteCoverage>, String> {
    let image = image::open(path).map_err(|error| format!("cannot load sprite {path}: {error}"))?.into_rgba8();
    let (width, height) = image.dimensions();
    let mut heights = vec![0u32; width as usize];
    let mut visible: Option<[u32; 4]> = None;
    let mut opaque_bounds: Option<[u32; 4]> = None;
    let mut best: Option<[u32; 4]> = None;
    let mut best_area = 0u64;
    let stride = width as usize + 1;
    let mut nonzero = vec![0u32; stride * (height as usize + 1)];
    let mut nonopaque = nonzero.clone();
    for y in 0..height {
        for x in 0..width {
            let alpha = image.get_pixel(x, y)[3];
            let i = (y as usize + 1) * stride + x as usize + 1;
            for (integral, value) in [(&mut nonzero, alpha > 0), (&mut nonopaque, alpha != 255)] {
                integral[i] = u32::from(value) + integral[i - 1] + integral[i - stride] - integral[i - stride - 1];
            }
            if alpha > 0 {
                match &mut visible {
                    Some(bounds) => {
                        bounds[0] = bounds[0].min(x);
                        bounds[1] = bounds[1].min(y);
                        bounds[2] = bounds[2].max(x + 1);
                        bounds[3] = bounds[3].max(y + 1);
                    }
                    None => visible = Some([x, y, x + 1, y + 1]),
                }
            }
            if alpha == 255 {
                match &mut opaque_bounds {
                    Some(bounds) => {
                        bounds[0] = bounds[0].min(x);
                        bounds[1] = bounds[1].min(y);
                        bounds[2] = bounds[2].max(x + 1);
                        bounds[3] = bounds[3].max(y + 1);
                    }
                    None => opaque_bounds = Some([x, y, x + 1, y + 1]),
                }
            }
            heights[x as usize] = if alpha == 255 { heights[x as usize] + 1 } else { 0 };
        }
        let mut stack: Vec<usize> = Vec::new();
        for x in 0..=width as usize {
            let current = if x == width as usize { 0 } else { heights[x] };
            while stack.last().is_some_and(|&index| heights[index] > current) {
                let index = stack.pop().expect("stack is nonempty");
                let left = stack.last().map_or(0, |previous| previous + 1);
                let area = (x - left) as u64 * u64::from(heights[index]);
                if area > best_area {
                    best_area = area;
                    best = Some([left as u32, y + 1 - heights[index], x as u32, y + 1]);
                }
            }
            stack.push(x);
        }
    }
    let coverage = Arc::new(SpriteCoverage {
        width: f64::from(width), height: f64::from(height),
        visible: visible.map(|b| b.map(f64::from)),
        opaque: best.map(|b| b.map(f64::from)),
        opaque_bounds: opaque_bounds.map(|b| b.map(f64::from)),
        nonzero, nonopaque,
    });
    Ok(coverage)
}

#[inline]
fn exact_bounds(rect: [f64; 4], source: [f64; 4], coverage: &SpriteCoverage) -> [f64; 4] {
    let sx = rect[2] / coverage.width;
    let sy = rect[3] / coverage.height;
    [rect[0] + source[0] * sx, rect[1] + source[1] * sy,
     rect[0] + source[2] * sx, rect[1] + source[3] * sy]
}

#[inline]
fn source_bounds(rect: [f64; 4], source: [f64; 4], coverage: &SpriteCoverage, inward: bool) -> [f64; 4] {
    let (sx, sy) = (rect[2] / coverage.width, rect[3] / coverage.height);
    // Both Cairo scaling passes may filter adjacent pixels; round conservatively in screen space.
    let (pad_x, pad_y) = (3.0 * sx + 4.0, 3.0 * sy + 4.0);
    let sign = if inward { 1.0 } else { -1.0 };
    [rect[0] + source[0] * sx + sign * pad_x,
     rect[1] + source[1] * sy + sign * pad_y,
     rect[0] + source[2] * sx - sign * pad_x,
     rect[1] + source[3] * sy - sign * pad_y]
}

#[inline]
fn mask_sum(mask: &[u32], coverage: &SpriteCoverage, rect: [f64; 4]) -> u32 {
    let x0 = rect[0].floor().clamp(0.0, coverage.width) as usize;
    let y0 = rect[1].floor().clamp(0.0, coverage.height) as usize;
    let x1 = rect[2].ceil().clamp(0.0, coverage.width) as usize;
    let y1 = rect[3].ceil().clamp(0.0, coverage.height) as usize;
    if x0 >= x1 || y0 >= y1 { return 0; }
    let stride = coverage.width as usize + 1;
    mask[y1 * stride + x1] + mask[y0 * stride + x0]
        - mask[y0 * stride + x1] - mask[y1 * stride + x0]
}

fn source_region(rect: [f64; 4], area: [f64; 4], coverage: &SpriteCoverage) -> [f64; 4] {
    let sx = coverage.width / rect[2];
    let sy = coverage.height / rect[3];
    let px = 3.0 + 4.0 * sx;
    let py = 3.0 + 4.0 * sy;
    [(area[0] - rect[0]) * sx - px, (area[1] - rect[1]) * sy - py,
     (area[2] - rect[0]) * sx + px, (area[3] - rect[1]) * sy + py]
}

fn covered_by_sprite(target: [f64; 4], target_sprite: [f64; 4], single: bool,
                     target_coverage: &SpriteCoverage, front_sprite: [f64; 4],
                     front_coverage: &SpriteCoverage) -> bool {
    const STEP: f64 = 4.0;
    let cells_x = ((target[2] - target[0]) / STEP).ceil() as usize;
    let cells_y = ((target[3] - target[1]) / STEP).ceil() as usize;
    if cells_x == 0 || cells_y == 0 || cells_x.saturating_mul(cells_y) > 16_384 {
        return false;
    }
    for cy in 0..cells_y {
        for cx in 0..cells_x {
            let x = target[0] + cx as f64 * STEP;
            let y = target[1] + cy as f64 * STEP;
            let area = [x, y, (x + STEP).min(target[2]), (y + STEP).min(target[3])];
            if single && mask_sum(&target_coverage.nonzero, target_coverage,
                                  source_region(target_sprite, area, target_coverage)) == 0 {
                continue;
            }
            // The later sprite must cover the whole screen cell, including its filtered boundary.
            if area[0] < front_sprite[0] + 1.0 || area[1] < front_sprite[1] + 1.0
                || area[2] > front_sprite[0] + front_sprite[2] - 1.0
                || area[3] > front_sprite[1] + front_sprite[3] - 1.0 {
                return false;
            }
            let source = source_region(front_sprite, area, front_coverage);
            if source[0] < 0.0 || source[1] < 0.0 || source[2] > front_coverage.width
                || source[3] > front_coverage.height || mask_sum(&front_coverage.nonopaque, front_coverage, source) != 0 {
                return false;
            }
        }
    }
    true
}

fn occlusion(width: f64, height: f64, geometry: &[f64], paths: &[String]) -> Result<Vec<usize>, String> {
    const STRIDE: usize = 10;
    if !width.is_finite() || !height.is_finite() || width < 0.0 || height < 0.0
        || paths.len().checked_mul(STRIDE) != Some(geometry.len()) || !geometry.iter().all(|v| v.is_finite())
    {
        return Err("invalid occlusion snapshot".into());
    }
    let mut resolved: HashMap<&str, Arc<SpriteCoverage>> = HashMap::new();
    let mut coverages = Vec::with_capacity(paths.len());
    for path in paths {
        if let Some(coverage) = resolved.get(path.as_str()) {
            coverages.push(Arc::clone(coverage));
        } else {
            let coverage = sprite_coverage(path)?;
            resolved.insert(path.as_str(), Arc::clone(&coverage));
            coverages.push(coverage);
        }
    }
    let mut later_opaque: Vec<([f64; 4], [f64; 4], Arc<SpriteCoverage>, Option<[f64; 4]>)> =
        Vec::with_capacity(paths.len());
    let mut visible = Vec::with_capacity(paths.len());
    for index in (0..paths.len()).rev() {
        let values = &geometry[index * STRIDE..(index + 1) * STRIDE];
        let target = [values[0], values[1], values[2], values[3]];
        let sprite = [values[4], values[5], values[6], values[7]];
        if target[2] <= 0.0 || target[3] <= 0.0 || sprite[2] <= 0.0 || sprite[3] <= 0.0
            || !(target[0] + target[2]).is_finite() || !(target[1] + target[3]).is_finite()
            || !(sprite[0] + sprite[2]).is_finite() || !(sprite[1] + sprite[3]).is_finite()
            || ![0.0, 1.0].contains(&values[8]) || ![0.0, 1.0].contains(&values[9])
        {
            return Err("invalid occlusion geometry".into());
        }
        let coverage = &coverages[index];
        let mut target_bounds = if values[8] == 1.0 {
            coverage.visible.map(|bounds| source_bounds(sprite, bounds, coverage, false))
                .unwrap_or([target[0] - 4.0, target[1] - 4.0, target[0] + target[2] + 4.0, target[1] + target[3] + 4.0])
        } else {
            [target[0] - 4.0, target[1] - 4.0, target[0] + target[2] + 4.0, target[1] + target[3] + 4.0]
        };
        target_bounds[0] = target_bounds[0].max(0.0);
        target_bounds[1] = target_bounds[1].max(0.0);
        target_bounds[2] = target_bounds[2].min(width);
        target_bounds[3] = target_bounds[3].min(height);
        let target_exact = if values[8] == 1.0 {
            coverage.visible.map(|visible| exact_bounds(sprite, visible, coverage))
        } else {
            Some([target[0], target[1], target[0] + target[2], target[1] + target[3]])
        }.map(|bounds| {
            // Only on-screen pixels are compared, so clip to the viewport like target_bounds.
            [bounds[0].max(0.0), bounds[1].max(0.0), bounds[2].min(width), bounds[3].min(height)]
        });
        let hidden = values[9] == 0.0 && target_bounds[0] < target_bounds[2] && target_bounds[1] < target_bounds[3]
            && later_opaque.iter().any(|(opaque, front_sprite, front_coverage, front_opaque_bounds)| {
                let bounds_ok = match (front_opaque_bounds, target_exact) {
                    (Some(front_bounds), Some(target_exact)) =>
                        target_exact[0] >= front_bounds[0] && target_exact[1] >= front_bounds[1] &&
                            target_exact[2] <= front_bounds[2] && target_exact[3] <= front_bounds[3],
                    _ => true,
                };
                bounds_ok && ((opaque[0] <= target_bounds[0] && opaque[1] <= target_bounds[1]
                    && opaque[2] >= target_bounds[2] && opaque[3] >= target_bounds[3])
                    || (front_sprite[0] < target_bounds[2] && front_sprite[1] < target_bounds[3]
                        && front_sprite[0] + front_sprite[2] > target_bounds[0]
                        && front_sprite[1] + front_sprite[3] > target_bounds[1]
                        && covered_by_sprite(target_bounds, sprite, values[8] == 1.0, coverage,
                                             *front_sprite, front_coverage)))
            });
        if !hidden { visible.push(index); }
        if let Some(source) = coverage.opaque {
            let opaque = source_bounds(sprite, source, coverage, true);
            if opaque[0] < opaque[2] && opaque[1] < opaque[3] {
                let front_opaque_bounds = coverage.opaque_bounds
                    .map(|bounds| exact_bounds(sprite, bounds, coverage));
                later_opaque.push((opaque, sprite, Arc::clone(coverage), front_opaque_bounds));
            }
        }
    }
    visible.reverse();
    Ok(visible)
}

pub fn unoccluded_indices(ruby: &Ruby, width: f64, height: f64, geometry: Vec<f64>, paths: Vec<String>) -> Result<RArray, Error> {
    let indices = occlusion(width, height, &geometry, &paths)
        .map_err(|message| Error::new(ruby.exception_arg_error(), message))?;
    Ok(ruby.ary_from_vec(indices))
}

fn visible(view: &[f64], bounds: &[f64], positions: &[f64]) -> Result<Vec<usize>, &'static str> {
    if view.len() != 5 || bounds.len() != 4 || positions.len() % 2 != 0
        || !view.iter().chain(bounds).chain(positions).all(|v| v.is_finite())
        || view[0] < 0.0 || view[1] < 0.0 || view[2] <= 0.0
        || bounds[0] > bounds[2] || bounds[1] > bounds[3]
    {
        return Err("invalid visibility snapshot");
    }
    let (width, height, tile, map_x, map_y) = (view[0], view[1], view[2], view[3], view[4]);
    let offsets = [bounds[0] * tile, bounds[1] * tile, bounds[2] * tile, bounds[3] * tile];
    if !offsets.iter().all(|v| v.is_finite()) {
        return Err("visibility bounds outside supported range");
    }
    let mut result = Vec::with_capacity(positions.len() / 2);
    for (index, point) in positions.chunks_exact(2).enumerate() {
        let x = map_x + point[0] * tile;
        let y = map_y + point[1] * tile;
        if !x.is_finite() || !y.is_finite() {
            return Err("visibility position outside supported range");
        }
        // Include an extra pixel around the sprite for rasterization and rounding.
        if x + offsets[2] >= -1.0 && y + offsets[3] >= -1.0
            && x + offsets[0] <= width + 1.0 && y + offsets[1] <= height + 1.0
        {
            result.push(index);
        }
    }
    Ok(result)
}

pub fn visible_indices(ruby: &Ruby, view: Vec<f64>, bounds: Vec<f64>, positions: Vec<f64>) -> Result<RArray, Error> {
    let indices = visible(&view, &bounds, &positions)
        .map_err(|message| Error::new(ruby.exception_arg_error(), message))?;
    Ok(ruby.ary_from_vec(indices))
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{Rgba, RgbaImage};
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn occlusion_requires_full_opaque_coverage_in_draw_order() {
        let nonce = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let directory = std::env::temp_dir().join(format!("survive-occlusion-{}-{nonce}", std::process::id()));
        std::fs::create_dir(&directory).unwrap();
        let opaque = directory.join("opaque.png");
        let hole = directory.join("hole.png");
        let translucent = directory.join("translucent.png");
        let mut image = RgbaImage::from_pixel(100, 100, Rgba([1, 2, 3, 255]));
        image.save(&opaque).unwrap();
        image.put_pixel(50, 50, Rgba([0, 0, 0, 0]));
        image.save(&hole).unwrap();
        RgbaImage::from_pixel(100, 100, Rgba([1, 2, 3, 254])).save(&translucent).unwrap();
        let front = opaque.to_string_lossy().to_string();
        let transparent = hole.to_string_lossy().to_string();
        let rects = [
            40.0, 40.0, 10.0, 10.0, 40.0, 40.0, 10.0, 10.0, 1.0, 0.0,
            0.0, 0.0, 100.0, 100.0, 0.0, 0.0, 100.0, 100.0, 1.0, 0.0,
        ];
        assert_eq!(occlusion(100.0, 100.0, &rects, &[front.clone(), front.clone()]).unwrap(), [1]);
        assert_eq!(occlusion(100.0, 100.0, &rects, &[front.clone(), transparent]).unwrap(), [0, 1]);
        assert_eq!(occlusion(100.0, 100.0, &rects, &[front.clone(), translucent.to_string_lossy().to_string()]).unwrap(), [0, 1]);
        let mut reversed = rects[10..].to_vec();
        reversed.extend_from_slice(&rects[..10]);
        assert_eq!(occlusion(100.0, 100.0, &reversed, &[front.clone(), front.clone()]).unwrap(), [0, 1]);
        let mut protected = rects;
        protected[9] = 1.0;
        assert_eq!(occlusion(100.0, 100.0, &protected, &[front.clone(), front.clone()]).unwrap(), [0, 1]);
        let mut partial = rects;
        partial[0] = 0.0;
        partial[4] = 0.0;
        assert_eq!(occlusion(100.0, 100.0, &partial, &[front.clone(), front.clone()]).unwrap(), [0, 1]);
        assert!(occlusion(100.0, 100.0, &rects[..19], &[front.clone(), front]).is_err());
        std::fs::remove_file(opaque).unwrap();
        std::fs::remove_file(hole).unwrap();
        std::fs::remove_file(translucent).unwrap();
        std::fs::remove_dir(directory).unwrap();
    }

    #[test]
    fn keeps_intersections_and_preserves_input_order() {
        let bounds = [-0.2, -0.65, 1.2, 1.05];
        let view = [100.0, 100.0, 10.0, 0.0, 0.0];
        let positions = [0.0, 0.0, -1.2, 5.0, -1.31, 5.0, 10.3, 5.0,
                         10.31, 5.0, 5.0, -1.05, 5.0, -1.16, 5.0, 10.75, 5.0, 10.76];
        assert_eq!(visible(&view, &bounds, &positions).unwrap(), [0, 1, 3, 5, 7]);
    }

    #[test]
    fn duplicate_coordinates_keep_every_object_visible() {
        // Два разных объекта в одной клетке (например, дроп на клетке сундука)
        // должны рисоваться оба: дедубликация по координатам здесь недопустима.
        let bounds = [-0.2, -0.65, 1.2, 1.05];
        let view = [100.0, 100.0, 10.0, 0.0, 0.0];
        let positions = [5.0, 5.0, 5.0, 5.0];
        assert_eq!(visible(&view, &bounds, &positions).unwrap(), [0, 1]);
    }

    #[test]
    fn tracks_fractional_camera_and_rejects_malformed_data() {
        let bounds = [-0.2, -0.65, 1.2, 1.05];
        let positions = [-1.4, 0.0];
        assert!(visible(&[100.0, 100.0, 10.0, 0.0, 0.0], &bounds, &positions).unwrap().is_empty());
        assert_eq!(visible(&[100.0, 100.0, 10.0, 1.0, 0.0], &bounds, &positions).unwrap(), [0]);
        assert!(visible(&[100.0, 100.0, 0.0, 0.0, 0.0], &bounds, &positions).is_err());
        assert!(visible(&[100.0, 100.0, 10.0, 0.0, 0.0], &bounds, &[f64::NAN, 0.0]).is_err());
        assert!(visible(&[100.0, 100.0, 10.0, 0.0, 0.0], &bounds, &[1.0]).is_err());
    }

    #[test]
    fn conservative_bounds_cover_all_current_entity_and_drop_sprites() {
        let bounds = [-0.2, -0.65, 1.2, 1.05];
        let sprites: [[f64; 4]; 6] = [
            [-0.2, -0.65, 1.2, 1.05], // tree
            [-0.1, -0.05, 1.1, 1.0], // mobs, boats, objects
            [-0.05, -0.4, 1.05, 0.99], // player with movement bob
            [-0.18, 0.12, 1.18, 0.97], // dead player
            [-0.15, 0.2, 1.15, 1.0], // occupied boat
            [0.25, 0.42, 0.75, 0.94], // dropped item and shadow
        ];
        for (width, height, tile, map_x, map_y) in [
            (100.0, 100.0, 35.0, 32.5, 32.5),
            (1300.0, 900.0, 81.8, 632.4, 410.7),
            (500.0, 250.0, 35.0, -200.25, -101.5),
        ] {
            let view = [width, height, tile, map_x, map_y];
            for x in -20..=20 {
                for y in -20..=20 {
                    let wx = x as f64 + 0.37;
                    let wy = y as f64 - 0.28;
                    let px = map_x + wx * tile;
                    let py = map_y + wy * tile;
                    let intersects = sprites.iter().any(|b| {
                        px + b[2] * tile >= 0.0 && py + b[3] * tile >= 0.0
                            && px + b[0] * tile <= width && py + b[1] * tile <= height
                    });
                    if intersects {
                        assert_eq!(visible(&view, &bounds, &[wx, wy]).unwrap(), [0], "position {wx}, {wy}");
                    }
                }
            }
        }
    }
}
