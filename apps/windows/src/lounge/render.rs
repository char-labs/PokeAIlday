//! `HGSSLoungeRenderer`, `HGSSLoungeFloorMesh` and `HGSSLoungeCamera` as a 256 × 192 software rasterizer: the
//! Pokémon Center's converted land model, unlit and textured with nearest sampling, under the type-4 orthographic
//! field camera, with the actors' cards and shadows.

use std::collections::HashMap;
use std::path::Path;

use serde::Deserialize;

use crate::canvas::Image;

pub const WIDTH: usize = 256;
pub const HEIGHT: usize = 192;

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Material {
    pub texture: Option<String>,
    pub repeat_s: bool,
    pub repeat_t: bool,
    pub mirror_s: bool,
    pub mirror_t: bool,
    pub alpha: i64,
    pub shows_back: bool,
    pub shows_front: bool,
}

#[derive(Clone, Deserialize)]
pub struct Mesh {
    pub material: usize,
    pub positions: Vec<f32>,
    pub uvs: Vec<f32>,
    pub colors: Vec<f32>,
}

#[derive(Clone, Deserialize)]
pub struct FloorMesh {
    pub materials: Vec<Material>,
    pub meshes: Vec<Mesh>,
}

impl FloorMesh {
    pub fn load(folder: &Path, name: &str) -> Option<FloorMesh> {
        serde_json::from_slice(&std::fs::read(folder.join(format!("lounge-{name}.json"))).ok()?)
            .ok()
    }

    /// The (x, z) centre of a mesh's bounds.
    fn centre(mesh: &Mesh) -> (f32, f32) {
        let (mut lo, mut hi) = ([f32::MAX; 2], [f32::MIN; 2]);
        for p in mesh.positions.as_chunks::<3>().0 {
            for (i, v) in [p[0], p[2]].into_iter().enumerate() {
                lo[i] = lo[i].min(v);
                hi[i] = hi[i].max(v);
            }
        }
        ((lo[0] + hi[0]) / 2.0, (lo[1] + hi[1]) / 2.0)
    }
}

/// An HGSS field camera record; the Center's (type 4) projects orthographically.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Camera {
    pub distance: i32,
    pub angle_x: u16,
    pub perspective_angle: u16,
    pub near: f32,
}

impl Camera {
    pub const CENTER: Camera = Camera {
        distance: 0x0061_B89B,
        angle_x: 0xDC82,
        perspective_angle: 0x0281,
        near: 0x0009_6000 as f32 / 4096.0,
    };

    fn radians(index: u16) -> f32 {
        index as f32 / 65536.0 * 2.0 * std::f32::consts::PI
    }

    /// How far below the horizon the camera looks.
    pub fn pitch(&self) -> f32 {
        Self::radians(0u16.wrapping_sub(self.angle_x))
    }

    /// Orthographic half height: tan(angle) × distance.
    pub fn half_height(&self) -> f32 {
        Self::radians(self.perspective_angle).tan() * self.distance as f32 / 4096.0
    }

    /// A vertical card this tall shows its 32 sprite pixels as 32 screen pixels.
    pub fn actor_height(&self) -> f32 {
        32.0 / self.pitch().cos()
    }

    /// Where a world point lands on the 256 × 192 screen looking at `target` (y down), with its depth.
    pub fn project(&self, point: [f32; 3], target: [f32; 3]) -> [f32; 3] {
        let (s, c) = self.pitch().sin_cos();
        let d = self.distance as f32 / 4096.0;
        let v = [
            point[0] - target[0],
            point[1] - (target[1] + s * d),
            point[2] - (target[2] + c * d),
        ];
        let up = v[1] * c - v[2] * s;
        let depth = -v[1] * s - v[2] * c;
        let per_unit = HEIGHT as f32 / 2.0 / self.half_height();
        [
            WIDTH as f32 / 2.0 + v[0] * per_unit,
            HEIGHT as f32 / 2.0 - up * per_unit,
            depth,
        ]
    }
}

pub(crate) fn linear(c: f32) -> f32 {
    if c <= 0.04045 {
        c / 12.92
    } else {
        ((c + 0.055) / 1.055).powf(2.4)
    }
}

pub(crate) fn encoded(c: f32) -> f32 {
    if c <= 0.003_130_8 {
        c * 12.92
    } else {
        1.055 * c.powf(1.0 / 2.4) - 0.055
    }
}

/// A decoded texture, straight (not premultiplied) linear RGBA in 0…1: SceneKit shades and blends in linear light.
pub struct Texture {
    width: usize,
    height: usize,
    texels: Vec<[f32; 4]>,
}

impl Texture {
    pub fn load(path: &Path) -> Option<Texture> {
        let image = Image::load(path)?;
        let texels = image
            .pixels
            .iter()
            .map(|&p| {
                let a = (p >> 24) as f32;
                let channel = |shift: u32| {
                    if a == 0.0 {
                        0.0
                    } else {
                        ((p >> shift) & 255) as f32 / a
                    }
                };
                [
                    linear(channel(16)),
                    linear(channel(8)),
                    linear(channel(0)),
                    a / 255.0,
                ]
            })
            .collect();
        Some(Texture {
            width: image.width as usize,
            height: image.height as usize,
            texels,
        })
    }

    fn sample(&self, u: f32, v: f32, wrap: Wrap) -> [f32; 4] {
        fn index(t: f32, size: usize, repeat: bool, mirror: bool) -> usize {
            let n = size as i64;
            let i = (t * size as f32).floor() as i64;
            let i = if mirror {
                let m = i.rem_euclid(2 * n);
                if m >= n { 2 * n - 1 - m } else { m }
            } else if repeat {
                i.rem_euclid(n)
            } else {
                i.clamp(0, n - 1)
            };
            i as usize
        }
        let x = index(u, self.width, wrap.repeat_s, wrap.mirror_s);
        let y = index(v, self.height, wrap.repeat_t, wrap.mirror_t);
        self.texels[y * self.width + x]
    }
}

#[derive(Clone, Copy, Default)]
struct Wrap {
    repeat_s: bool,
    repeat_t: bool,
    mirror_s: bool,
    mirror_t: bool,
}

#[derive(Clone, Copy, PartialEq)]
enum Cull {
    None,
    Back,
    Front,
}

#[derive(Clone, Copy)]
struct Paint<'a> {
    texture: Option<&'a Texture>,
    wrap: Wrap,
    opacity: f32,
    cull: Cull,
    /// Fragments under this alpha draw nothing and write no depth.
    cut: f32,
    writes_depth: bool,
}

#[derive(Clone, Copy)]
struct Vertex {
    position: [f32; 3],
    uv: [f32; 2],
    color: [f32; 3],
}

/// The colour and depth buffers of one frame.
pub struct Raster {
    color: Vec<[f32; 3]>,
    depth: Vec<f32>,
}

impl Raster {
    fn new() -> Raster {
        Raster {
            color: vec![[0.0; 3]; WIDTH * HEIGHT],
            depth: vec![f32::MAX; WIDTH * HEIGHT],
        }
    }

    fn triangle(&mut self, v: [Vertex; 3], paint: Paint) {
        let p = v.map(|v| v.position);
        let area =
            (p[1][0] - p[0][0]) * (p[2][1] - p[0][1]) - (p[2][0] - p[0][0]) * (p[1][1] - p[0][1]);
        if area == 0.0 {
            return;
        }
        // Counter-clockwise in world space turns negative on a y-down screen: that side is the front.
        let front = area < 0.0;
        if (paint.cull == Cull::Back && !front) || (paint.cull == Cull::Front && front) {
            return;
        }
        let min_x = p
            .iter()
            .map(|q| q[0])
            .fold(f32::MAX, f32::min)
            .floor()
            .max(0.0) as usize;
        let max_x = (p.iter().map(|q| q[0]).fold(f32::MIN, f32::max).ceil() as isize)
            .min(WIDTH as isize - 1);
        let min_y = p
            .iter()
            .map(|q| q[1])
            .fold(f32::MAX, f32::min)
            .floor()
            .max(0.0) as usize;
        let max_y = (p.iter().map(|q| q[1]).fold(f32::MIN, f32::max).ceil() as isize)
            .min(HEIGHT as isize - 1);
        if max_x < 0 || max_y < 0 {
            return;
        }
        let edge = |a: [f32; 3], b: [f32; 3], x: f32, y: f32| {
            (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])
        };
        for y in min_y..=max_y as usize {
            for x in min_x..=max_x as usize {
                let (cx, cy) = (x as f32 + 0.5, y as f32 + 0.5);
                let w = [
                    edge(p[1], p[2], cx, cy) / area,
                    edge(p[2], p[0], cx, cy) / area,
                    edge(p[0], p[1], cx, cy) / area,
                ];
                if w.iter().any(|&w| w < 0.0) {
                    continue;
                }
                let i = y * WIDTH + x;
                let depth = w[0] * p[0][2] + w[1] * p[1][2] + w[2] * p[2][2];
                if depth > self.depth[i] {
                    continue;
                }
                let mix = |f: &dyn Fn(&Vertex) -> f32| {
                    w[0] * f(&v[0]) + w[1] * f(&v[1]) + w[2] * f(&v[2])
                };
                let texel = paint.texture.map_or([1.0; 4], |t| {
                    t.sample(mix(&|v| v.uv[0]), mix(&|v| v.uv[1]), paint.wrap)
                });
                let alpha = texel[3] * paint.opacity;
                if alpha < paint.cut {
                    continue;
                }
                let dst = &mut self.color[i];
                for c in 0..3 {
                    let src = texel[c] * mix(&|v| v.color[c]);
                    dst[c] = src * alpha + dst[c] * (1.0 - alpha);
                }
                if paint.writes_depth {
                    self.depth[i] = depth;
                }
            }
        }
    }

    /// The frame as an opaque 0xAARRGGBB image.
    pub fn image(&self) -> Image {
        let byte = |c: f32| (encoded(c.clamp(0.0, 1.0)) * 255.0).round() as u32;
        Image {
            width: WIDTH as u32,
            height: HEIGHT as u32,
            pixels: self
                .color
                .iter()
                .map(|c| 0xFF00_0000 | byte(c[0]) << 16 | byte(c[1]) << 8 | byte(c[2]))
                .collect(),
        }
    }
}

/// A 32 × 32 cell of a four-column actor sheet standing on its bottom edge at `feet`.
pub struct Card<'a> {
    pub sheet: &'a str,
    pub row: usize,
    pub column: usize,
    pub feet: [f32; 3],
}

/// The Lounge's meshes and pictures, kept while the Lounge is open.
pub struct Scene {
    room: FloorMesh,
    /// (mesh, origin) of the link counters' gates and back doors, shut.
    props: Vec<(FloorMesh, [f32; 3])>,
    textures: HashMap<String, Option<Texture>>,
    /// Indices of the room's meshes showing the heal machine's screen, and the PC's.
    monitors: Vec<usize>,
    pc_screens: Vec<usize>,
    monitor_textures: Vec<String>,
    /// pc_mb's ball on the tray, its six spots and both patterns' keys (lounge-heal.json).
    ball: Option<FloorMesh>,
    ball_spots: Vec<[f32; 3]>,
    ball_textures: Vec<String>,
    ball_keys: Vec<[u32; 2]>,
    monitor_keys: Vec<[u32; 2]>,
}

/// The idle state of the room's screens.
#[derive(Clone, Copy, Default)]
pub struct Screens {
    /// `LoungeHealing.idleMonitorPicture`'s index into the monitor pictures.
    pub heal: usize,
    pub pc_on: bool,
    /// Balls on the heal machine's tray, and the ball pattern's picture.
    pub balls: usize,
    pub ball: usize,
}

/// One frame's contents beyond the room.
pub struct Shot<'a> {
    /// The camera's target: the player's feet in scene units.
    pub target: [f32; 3],
    pub cards: Vec<Card<'a>>,
    /// Scene positions of the cards' shadows.
    pub shadows: Vec<[f32; 3]>,
    pub screens: Screens,
    /// The doormat arrow's centre: h_exit, one flat 16 × 16 quad pointing south.
    pub arrow: Option<[f32; 3]>,
    /// The trade and battle counters' gate angle (degrees) and back door frame (0 shut … 9 open).
    pub doors: [(f32, f32); 2],
}

/// A prop's turn about y (radians) and its x scale.
#[derive(Clone, Copy)]
struct Pose {
    turn: f32,
    scale_x: f32,
}

impl Pose {
    const REST: Pose = Pose {
        turn: 0.0,
        scale_x: 1.0,
    };
}

/// Field sprites stand 6 units south of their position, in tiles.
pub const SPRITE_SOUTH: f32 = 6.0 / 16.0;

/// The scene point over a tile position's centre.
pub fn feet(x: f32, z: f32, y: f32) -> [f32; 3] {
    [x * 16.0 + 8.0, y, z * 16.0 + 8.0]
}

/// The shadow under a sprite: just above the ground, 0.5 west and 1 south of the card's feet.
pub fn shadow_spot(x: f32, z: f32, y: f32) -> [f32; 3] {
    let f = feet(x, z + SPRITE_SOUTH, y + 1.0 / 16.0);
    [f[0] - 0.5, f[1], f[2] + 1.0]
}

#[derive(Deserialize)]
struct Heal {
    anchor: [f32; 3],
    offsets: Vec<[f32; 3]>,
    ball: Pattern,
    monitor: Pattern,
}

#[derive(Deserialize)]
struct Pattern {
    keys: Vec<[u32; 2]>,
    textures: Vec<String>,
    material: String,
}

impl Scene {
    /// Whether one 32 × 32 cell of a 4-column actor sheet draws a pixel at (x, y), counted from the cell's top left
    /// (`HGSSLoungeRenderer.draws`).
    pub fn draws(&self, sheet: &str, row: usize, column: usize, x: i64, y: i64) -> bool {
        let Some(Some(t)) = self.textures.get(&format!("{sheet}.png")) else {
            return false;
        };
        if !(0..32).contains(&x) || !(0..32).contains(&y) {
            return false;
        }
        let k = (t.width / 128).max(1);
        let (px, py) = ((column * 32 + x as usize) * k, (row * 32 + y as usize) * k);
        px < t.width && t.texels.get(py * t.width + px).is_some_and(|p| p[3] > 0.0)
    }

    /// Reads the room from `HGSSLoungeArtwork/scenes`; `doors` are the gate and door origins from the layout.
    pub fn load(folder: &Path, doors: &[([f32; 3], [f32; 3])]) -> Option<Scene> {
        let room = FloorMesh::load(folder, "1F")?;
        let mut props = Vec::new();
        if let (Some(gate), Some(door)) = (
            FloorMesh::load(folder, "gate"),
            FloorMesh::load(folder, "door"),
        ) {
            for &(g, d) in doors {
                props.push((gate.clone(), g));
                props.push((door.clone(), d));
            }
        }
        let heal: Option<Heal> = std::fs::read(folder.join("lounge-heal.json"))
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok());
        let (mut monitors, mut pc_screens) = (Vec::new(), Vec::new());
        let mut ball_spots = Vec::new();
        let (mut ball_textures, mut ball_keys, mut monitor_keys) =
            (Vec::new(), Vec::new(), Vec::new());
        let monitor_textures = match heal {
            Some(heal) => {
                ball_spots = heal
                    .offsets
                    .iter()
                    .map(|o| {
                        [
                            heal.anchor[0] + o[0],
                            heal.anchor[1] + o[1],
                            heal.anchor[2] + o[2],
                        ]
                    })
                    .collect();
                (ball_textures, ball_keys) = (heal.ball.textures, heal.ball.keys);
                monitor_keys = heal.monitor.keys;
                for (i, mesh) in room.meshes.iter().enumerate() {
                    if room.materials[mesh.material].texture.as_deref()
                        != Some(heal.monitor.material.as_str())
                    {
                        continue;
                    }
                    // machine_pc03's screen stands about 23 units from the heal's anchor; the PC's about 60.
                    let (x, z) = FloorMesh::centre(mesh);
                    let reach =
                        ((x - heal.anchor[0]).powi(2) + (z - heal.anchor[2]).powi(2)).sqrt();
                    if reach < 40.0 {
                        &mut monitors
                    } else {
                        &mut pc_screens
                    }
                    .push(i);
                }
                heal.monitor.textures
            }
            None => Vec::new(),
        };
        // Every picture of the folder is read here, on the loading worker; drawing never touches the disk.
        let textures = std::fs::read_dir(folder)
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|entry| {
                let name = entry.file_name().into_string().ok()?;
                name.ends_with(".png").then(|| {
                    let texture = Texture::load(&entry.path());
                    (name, texture)
                })
            })
            .collect();
        Some(Scene {
            room,
            props,
            textures,
            monitors,
            pc_screens,
            monitor_textures,
            ball: FloorMesh::load(folder, "heal-ball"),
            ball_spots,
            ball_textures,
            ball_keys,
            monitor_keys,
        })
    }

    /// The monitor's and the balls' pictures at a frame of the running machine.
    pub fn heal_pictures(&self, frame: u32) -> (usize, usize) {
        (
            super::healing::pattern_texture(&self.monitor_keys, frame),
            super::healing::pattern_texture(&self.ball_keys, frame),
        )
    }

    pub fn render(&self, shot: &Shot) -> Image {
        let camera = Camera::CENTER;
        let screen_texture = |i: usize, scene: &Scene| -> Option<String> {
            if scene.monitors.contains(&i) {
                return scene.monitor_textures.get(shot.screens.heal).cloned();
            }
            if scene.pc_screens.contains(&i) {
                let last = scene.monitor_textures.len().saturating_sub(1);
                return scene
                    .monitor_textures
                    .get(if shot.screens.pc_on { last } else { 0 })
                    .cloned();
            }
            None
        };
        let mut raster = Raster::new();
        let texture = |name: &str| self.textures.get(name).and_then(Option::as_ref);
        let project = |p: [f32; 3]| camera.project(p, shot.target);
        let paint_of = |m: &Material, name: Option<&str>| Paint {
            texture: name.and_then(texture),
            wrap: Wrap {
                repeat_s: m.repeat_s,
                repeat_t: m.repeat_t,
                mirror_s: m.mirror_s,
                mirror_t: m.mirror_t,
            },
            opacity: m.alpha as f32 / 31.0,
            cull: match (m.shows_front, m.shows_back) {
                (true, true) => Cull::None,
                (true, false) => Cull::Back,
                _ => Cull::Front,
            },
            cut: 0.004,
            writes_depth: true,
        };
        // A prop's node: scaled along x, turned about y, then placed (SceneKit's order).
        let draw_mesh =
            |raster: &mut Raster, mesh: &Mesh, origin: [f32; 3], pose: Pose, paint: Paint| {
                let (sin, cos) = pose.turn.sin_cos();
                let vertex = |i: usize| Vertex {
                    position: project({
                        let (x, z) = (
                            mesh.positions[i * 3] * pose.scale_x,
                            mesh.positions[i * 3 + 2],
                        );
                        [
                            x * cos + z * sin + origin[0],
                            mesh.positions[i * 3 + 1] + origin[1],
                            -x * sin + z * cos + origin[2],
                        ]
                    }),
                    uv: [mesh.uvs[i * 2], mesh.uvs[i * 2 + 1]],
                    color: [
                        mesh.colors[i * 3],
                        mesh.colors[i * 3 + 1],
                        mesh.colors[i * 3 + 2],
                    ],
                };
                for t in 0..mesh.positions.len() / 9 {
                    raster.triangle([vertex(t * 3), vertex(t * 3 + 1), vertex(t * 3 + 2)], paint);
                }
            };
        // Opaque meshes first, then the translucent ones far to near, as SceneKit sorts them.
        let mut translucent = Vec::new();
        let meshes = self
            .room
            .meshes
            .iter()
            .enumerate()
            .map(|(i, m)| {
                (
                    &self.room.materials,
                    m,
                    [0.0; 3],
                    Pose::REST,
                    screen_texture(i, self),
                )
            })
            .chain(self.props.iter().enumerate().flat_map(|(i, (p, origin))| {
                // Props come gate, door per counter, trade first; p_door_op slides the door east while narrowing.
                let (angle, door) = shot.doors.get(i / 2).copied().unwrap_or_default();
                let (origin, pose) = if i % 2 == 0 {
                    (
                        *origin,
                        Pose {
                            turn: angle.to_radians(),
                            scale_x: 1.0,
                        },
                    )
                } else {
                    let scale_x = 1.0 - door / super::field::escort::DOOR_FRAMES as f32;
                    (
                        [origin[0] + door, origin[1], origin[2]],
                        Pose { turn: 0.0, scale_x },
                    )
                };
                p.meshes
                    .iter()
                    .map(move |m| (&p.materials, m, origin, pose, None))
            }))
            .chain(self.ball.iter().flat_map(|b| {
                let picture = self.ball_textures.get(shot.screens.ball).cloned();
                self.ball_spots
                    .iter()
                    .take(shot.screens.balls)
                    .flat_map(move |spot| {
                        let picture = picture.clone();
                        b.meshes
                            .iter()
                            .map(move |m| (&b.materials, m, *spot, Pose::REST, picture.clone()))
                    })
            }));
        for (materials, mesh, origin, pose, swap) in meshes {
            let material = &materials[mesh.material];
            let paint = paint_of(material, swap.as_deref().or(material.texture.as_deref()));
            if material.alpha < 31 {
                let depth = project([
                    mesh.positions.first().copied().unwrap_or(0.0) + origin[0],
                    mesh.positions.get(1).copied().unwrap_or(0.0) + origin[1],
                    mesh.positions.get(2).copied().unwrap_or(0.0) + origin[2],
                ])[2];
                translucent.push((depth, mesh, origin, pose, paint));
            } else {
                draw_mesh(&mut raster, mesh, origin, pose, paint);
            }
        }
        // Cards: alpha-tested quads facing the camera, 32 wide and tall enough to show 32 pixels.
        let height = camera.actor_height();
        for card in &shot.cards {
            let Some(sheet) = texture(&format!("{}.png", card.sheet)) else {
                continue;
            };
            let rows = (sheet.height / 32).max(1) as f32;
            let (u0, u1) = (card.column as f32 * 0.25, (card.column + 1) as f32 * 0.25);
            let (v0, v1) = (card.row as f32 / rows, (card.row + 1) as f32 / rows);
            let f = card.feet;
            let corner = |dx: f32, dy: f32, u: f32, v: f32| Vertex {
                position: project([f[0] + dx, f[1] + dy, f[2]]),
                uv: [u, v],
                color: [1.0; 3],
            };
            let paint = Paint {
                texture: Some(sheet),
                wrap: Wrap::default(),
                opacity: 1.0,
                cull: Cull::None,
                cut: 0.5,
                writes_depth: true,
            };
            let (a, b) = (corner(-16.0, 0.0, u0, v1), corner(16.0, 0.0, u1, v1));
            let (c, d) = (corner(16.0, height, u1, v0), corner(-16.0, height, u0, v0));
            raster.triangle([a, b, c], paint);
            raster.triangle([a, c, d], paint);
        }
        translucent.sort_by(|a, b| b.0.total_cmp(&a.0));
        for (_, mesh, origin, pose, paint) in translucent {
            draw_mesh(&mut raster, mesh, origin, pose, paint);
        }
        if let (Some(a), Some(image)) = (shot.arrow, texture("lounge-exit-arrow.png")) {
            let paint = Paint {
                texture: Some(image),
                wrap: Wrap::default(),
                opacity: 1.0,
                cull: Cull::None,
                cut: 0.5,
                writes_depth: true,
            };
            let corner = |dx: f32, dz: f32, u: f32, v: f32| Vertex {
                position: project([a[0] + dx, a[1], a[2] + dz]),
                uv: [u, v],
                color: [1.0; 3],
            };
            let (p, q) = (corner(-8.0, -8.0, 0.0, 0.0), corner(8.0, -8.0, 1.0, 0.0));
            let (r, t) = (corner(8.0, 8.0, 1.0, 1.0), corner(-8.0, 8.0, 0.0, 1.0));
            raster.triangle([p, q, r], paint);
            raster.triangle([p, r, t], paint);
        }
        // Shadows: a flat 16 × 16 kage scaled 1.25, alpha 18 of 31 halved, depth tested but not written.
        if let Some(kage) = texture("lounge-field-shadow.png") {
            let half = 8.0 * 1.25;
            let paint = Paint {
                texture: Some(kage),
                wrap: Wrap::default(),
                opacity: 18.0 / 31.0 / 2.0,
                cull: Cull::None,
                cut: 0.01 * 18.0 / 31.0 / 2.0,
                writes_depth: false,
            };
            for s in &shot.shadows {
                let corner = |dx: f32, dz: f32, u: f32, v: f32| Vertex {
                    position: project([s[0] + dx, s[1], s[2] + dz]),
                    uv: [u, v],
                    color: [1.0; 3],
                };
                let (a, b) = (
                    corner(-half, -half, 0.0, 0.0),
                    corner(half, -half, 1.0, 0.0),
                );
                let (c, d) = (corner(half, half, 1.0, 1.0), corner(-half, half, 0.0, 1.0));
                raster.triangle([a, b, c], paint);
                raster.triangle([a, c, d], paint);
            }
        }
        raster.image()
    }
}
