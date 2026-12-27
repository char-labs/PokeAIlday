//! macOS `HGSSOriginalMovePlayback`, particles only: runs a move or common battle-animation script, then
//! simulates its emitters with the callback-17 / initialiser placement and the per-manager camera track.

use super::callback::{self, Context as CallbackContext};
use super::script::{self, Context, Playback, Script};
use super::{Camera, EmitterInstance, EmitterState, Program, Projection, Sample, Timeline, Vector};
use serde::Deserialize;
use std::collections::HashMap;

#[derive(Deserialize)]
pub struct Catalog {
    pub programs: HashMap<String, Program>,
    pub scripts: HashMap<String, Script>,
}

#[derive(Deserialize)]
struct Scripts {
    scripts: HashMap<String, Script>,
}

/// Reads `HGSSOriginalMoveEffects.json`, keeping only the programs `scripts` (from either file) can use.
pub fn read_scripts(bytes: &[u8]) -> Option<HashMap<String, Script>> {
    serde_json::from_slice::<Scripts>(bytes)
        .ok()
        .map(|s| s.scripts)
}

pub struct MovePlayback {
    pub script: Playback,
    pub motion: Timeline,
    programs: HashMap<i64, Program>,
    cameras: HashMap<(i64, i64), Vec<(i64, Camera)>>,
    actor_is_player: bool,
    target_is_actor: bool,
}

impl MovePlayback {
    pub fn new(
        source: &Script,
        programs: &HashMap<i64, Program>,
        actor_is_player: bool,
        seed: u32,
    ) -> MovePlayback {
        Self::with_variant(source, programs, actor_is_player, 0, seed, None)
    }

    pub fn with_variant(
        source: &Script,
        programs: &HashMap<i64, Program>,
        actor_is_player: bool,
        variant: i64,
        seed: u32,
        sprites: Option<&super::sprites::Catalog>,
    ) -> MovePlayback {
        let refs: HashMap<i64, &Program> = programs.iter().map(|(k, v)| (*k, v)).collect();
        let target_is_actor = source.targets_actor();
        let context = Context {
            attacker_is_player: actor_is_player,
            animation_flags: variant,
            target_is_actor,
        };
        let script = script::playback(
            source,
            &refs,
            context,
            &|prefix| {
                simulate(prefix, &refs, actor_is_player, target_is_actor, seed)
                    .0
                    .emitter_end_frames
            },
            &|task| sprites.and_then(|c| c.task_duration(task)),
        );
        let (motion, cameras) = simulate(&script, &refs, actor_is_player, target_is_actor, seed);
        // Keep only the programs this script touches.
        let used: std::collections::HashSet<i64> =
            script.emitters.iter().map(|e| e.resource_index).collect();
        let programs = programs
            .iter()
            .filter(|(k, _)| used.contains(k))
            .map(|(k, v)| (*k, v.clone()))
            .collect();
        MovePlayback {
            script,
            motion,
            programs,
            cameras,
            actor_is_player,
            target_is_actor,
        }
    }

    /// The pictures' task transforms on `frame` as (player, opponent); shadow heights are DS pixels.
    /// `shadow` and `foot` (DS foot distances) are (player, opponent).
    pub fn pictures(
        &self,
        frame: i64,
        shadow: (i64, i64),
        foot: (Option<f64>, Option<f64>),
    ) -> super::visuals::Sides {
        let ((actor, target), foot) = if self.actor_is_player {
            (shadow, foot)
        } else {
            ((shadow.1, shadow.0), (foot.1, foot.0))
        };
        let frame = super::visuals::frame(
            &self.script.tasks,
            frame,
            self.actor_is_player,
            self.target_is_actor,
            foot,
            (actor, target),
        );
        let (player, opponent) = frame.sides(self.actor_is_player);
        (player, opponent, frame.background())
    }

    pub fn duration(&self) -> i64 {
        self.script
            .duration
            .max(self.motion.duration() as i64)
            .max(1)
    }

    pub fn programs(&self) -> HashMap<i64, &Program> {
        self.programs.iter().map(|(k, v)| (*k, v)).collect()
    }

    /// The SPL buffer the screen shows: emitters deleted by a task callback before the draw are gone.
    pub fn presented_samples(&self, frame: i64) -> Vec<Sample> {
        let Some(samples) = usize::try_from(frame)
            .ok()
            .and_then(|f| self.motion.frames.get(f))
        else {
            return Vec::new();
        };
        let deletions = &self.motion.task_deletion_frames;
        samples
            .iter()
            .filter(|s| deletions.get(&s.instance_index) != Some(&(frame + 1)))
            .cloned()
            .collect()
    }

    pub fn projection(&self, sample: &Sample, frame: i64) -> Projection {
        let perspective = self
            .script
            .emitters
            .get(sample.instance_index)
            .is_some_and(|e| e.projection_type == 0);
        let camera = self
            .cameras
            .get(&(sample.manager_slot, sample.manager_generation))
            .and_then(|track| track.iter().rev().find(|(f, _)| *f <= frame))
            .map(|(_, c)| *c);
        Projection {
            perspective,
            camera,
        }
    }
}

type Cameras = HashMap<(i64, i64), Vec<(i64, Camera)>>;

fn simulate(
    script: &Playback,
    programs: &HashMap<i64, &Program>,
    actor_is_player: bool,
    target_is_actor: bool,
    seed: u32,
) -> (Timeline, Cameras) {
    let instances: Vec<EmitterInstance> = script
        .emitters
        .iter()
        .map(|e| EmitterInstance {
            program_index: e.resource_index,
            manager_slot: e.slot,
            manager_generation: e.manager_generation,
            manager_order: e.manager_order,
            emitter_index: e.emitter_index,
            start_frame: e.frame,
            position_mode: e.position_mode,
            destroy_frame: e.stop_frame,
            ..Default::default()
        })
        .collect();
    let mut cameras: HashMap<(i64, i64), Camera> = HashMap::new();
    let mut tracks: Cameras = HashMap::new();
    let actor_role = if actor_is_player { 0 } else { 1 };
    let target_role = if target_is_actor {
        actor_role
    } else {
        1 - actor_role
    };
    let mut update = |index: usize, local: i64, state: &mut EmitterState| {
        let Some(event) = script.emitters.get(index) else {
            return;
        };
        let Some(emitter) = programs
            .get(&event.resource_index)
            .and_then(|p| p.emitters.get(event.emitter_index))
        else {
            return;
        };
        let projection = Projection {
            perspective: event.projection_type == 0,
            camera: None,
        };
        // 31B90 copies absolute SPL table positions.
        let (Some(actor), Some(target)) = (
            projection.variant_position(actor_role, 0),
            projection.variant_position(target_role, 0),
        ) else {
            return;
        };
        if local == 0 {
            let manager = (event.slot, event.manager_generation);
            let mut camera = cameras.get(&manager).copied().unwrap_or_default();
            // Source 63 flips the camera up at each creation.
            if event.mirror_y {
                camera.up.y = -camera.up.y;
            }
            let variants = |role| -> HashMap<usize, Vector> {
                (0..12)
                    .filter_map(|v| projection.variant_position(role, v).map(|p| (v, p)))
                    .collect()
            };
            if event.position_mode == 17 {
                let context = CallbackContext {
                    actor,
                    target,
                    actor_is_player,
                    target_is_actor,
                    actor_variants: variants(actor_role),
                    target_variants: variants(target_role),
                };
                let configuration = callback::configure(emitter, &event.callback, &context, state);
                let actor_look = context.actor_variants.get(&10).copied().unwrap_or(actor);
                let target_look = context.target_variants.get(&10).copied().unwrap_or(target);
                camera = camera.configured(
                    configuration.camera_selector,
                    configuration.camera_arguments.as_deref(),
                    actor_look,
                    target_look,
                );
            } else {
                let behavior = |kind: i64| {
                    emitter
                        .behaviors
                        .iter()
                        .find(|b| b.first() == Some(&kind) && b.len() >= 4)
                        .map(|b| Vector::from_slice(&b[1..4]))
                };
                if let Some(placement) = projection.initial_placement(
                    event.position_mode,
                    actor,
                    target,
                    actor_is_player,
                    Vector::from_slice(&emitter.base_position),
                    &event.callback,
                    behavior(29),
                    behavior(26),
                ) {
                    state.position = placement.origin;
                    if let Some(axis) = placement.axis {
                        state.axis = axis;
                    }
                    if let Some((kind, goal)) = placement.behavior {
                        state.behavior_targets.insert(kind, goal);
                    }
                }
                // HGSSParticleCamera.initializer
                if event.position_mode == 1 {
                    let angles = camera.angles;
                    camera.set_angles(angles);
                }
                if event.position_mode == 2 {
                    camera.up =
                        Vector::new(0.0, if actor_is_player { -4096.0 } else { 4096.0 }, 0.0);
                }
            }
            cameras.insert(manager, camera);
            tracks
                .entry(manager)
                .or_default()
                .push((event.frame, camera));
        }
        for task in script
            .tasks
            .iter()
            .filter(|t| t.emitter_event_index == Some(index))
        {
            if [65, 66, 72, 73].contains(&task.id)
                && let Some(duration) = script::task_duration(task.id, &task.arguments)
            {
                let orbit = i64::from(task.id == 72);
                let held = if task.id == 65 && task.arguments.len() > 7 {
                    task.arguments[4]
                        .max(0)
                        .min((task.arguments[7] >> 16) & 0xffff)
                } else {
                    0
                };
                if event.frame + local >= task.frame + duration - orbit - held {
                    state.delete_at_oldest_particle_end = true;
                }
            }
            if let Some(position) =
                task.emitter_position(event.frame + local, actor, target, actor_is_player)
            {
                // The task callbacks write only emitter x/y; z stays as placed at creation.
                let z = state.position.z;
                state.position = position + Vector::from_slice(&emitter.base_position);
                state.position.z = z;
            }
        }
    };
    let motion = super::simulate(programs, &instances, seed, 200, Some(&mut update));
    (motion, tracks)
}

/// BATTLE_ANIMATION_SHINY (common animation 11) for each shiny side, simulated on a worker.
pub struct Sparkle {
    player: Option<MovePlayback>,
    opponent: Option<MovePlayback>,
    textures: std::cell::RefCell<super::raster::Textures>,
}

pub const SHINY_ANIMATION: &str = "11";

impl Sparkle {
    /// Reads the scripts and programs under `HGSSMoveEffects`; `None` when neither side is shiny or a file is missing.
    pub fn read(folder: &std::path::Path, shiny: [bool; 2]) -> Option<Sparkle> {
        if !shiny.iter().any(|s| *s) {
            return None;
        }
        let common = read_scripts(
            &crate::assets::read(folder.join("HGSSCommonBattleAnimations.json")).ok()?,
        )?;
        let source = common.get(SHINY_ANIMATION)?;
        let catalog: Catalog = serde_json::from_slice(
            &crate::assets::read(folder.join("HGSSOriginalMoveEffects.json")).ok()?,
        )
        .ok()?;
        let programs: HashMap<i64, Program> = catalog
            .programs
            .into_iter()
            .filter_map(|(k, v)| k.parse().ok().map(|k| (k, v)))
            .collect();
        let side = |player: bool, wanted: bool| {
            wanted.then(|| MovePlayback::new(source, &programs, player, 1))
        };
        let (player, opponent) = (side(true, shiny[0]), side(false, shiny[1]));
        let mut names: Vec<String> = [&player, &opponent]
            .into_iter()
            .flatten()
            .flat_map(|p| {
                p.programs
                    .values()
                    .flat_map(|g| g.textures.clone())
                    .collect::<Vec<_>>()
            })
            .collect();
        names.sort();
        names.dedup();
        Some(Sparkle {
            textures: std::cell::RefCell::new(super::raster::Textures::preloaded(folder, &names)),
            player,
            opponent,
        })
    }

    fn side(&self, player: bool) -> Option<&MovePlayback> {
        if player {
            self.player.as_ref()
        } else {
            self.opponent.as_ref()
        }
    }

    /// The animation's length in original frames, `None` when that side is not shiny.
    pub fn duration(&self, player: bool) -> Option<i64> {
        self.side(player).map(MovePlayback::duration)
    }

    /// The 256 × 192 particle plane shown on original `frame`: the SPL buffer trails by one tick.
    pub fn plane(&self, player: bool, frame: i64) -> Option<Vec<u32>> {
        let playback = self.side(player)?;
        let shown = frame - 1;
        let samples = playback.presented_samples(shown);
        super::raster::render(
            &samples,
            &playback.programs(),
            &|s| playback.projection(s, shown),
            &[],
            &mut self.textures.borrow_mut(),
        )
    }
}

/// (move id, actor is the player, animation variant): one original move animation. A negative id is the common
/// battle animation of that number (`HGSSCommonBattleAnimations.json`).
pub type Key = (i64, bool, i64);

/// The original animations of a turn's moves, simulated on a worker with their textures.
pub struct Effects {
    playbacks: HashMap<Key, MovePlayback>,
    textures: std::cell::RefCell<super::raster::Textures>,
    /// `HGSSMoveBackgrounds` with the pictures these moves show; `None` when no move has one or it is missing.
    backgrounds: Option<super::backgrounds::Backgrounds>,
    /// `HGSSMoveSpriteEffects` and the cell pictures these moves' sprite tasks use.
    sprites: Option<(
        super::sprites::Catalog,
        HashMap<String, crate::canvas::Image>,
    )>,
    /// `HGSSNativeWindowArtwork` groups 0–3 that tasks 80–83 of these moves show.
    windows: HashMap<i64, crate::canvas::Image>,
    /// `HGSSMovePresentationFlags`: each move's attribute byte 11, by move id.
    flags: Vec<i64>,
}

/// One copy of a picture to draw (`HGSSBattleScene.cloneCommands`), in points.
pub struct CloneDraw {
    /// Copies the player's picture (else the opponent's).
    pub player: bool,
    pub center: (f64, f64),
    pub pivot: (f64, f64),
    pub scale: (f64, f64),
    /// (EVA, EVB) of the OBJ blend; (16, 0) is opaque.
    pub blend: (i64, i64),
    /// `HGSSSpritePalette.tone`: gray scaled by tone/256.
    pub tone: Option<i64>,
    /// (RGB555, amount) palette blend.
    pub tint: Option<(i64, f64)>,
    /// BG priority above 1: drawn behind the particles and the pictures.
    pub behind: bool,
    pub mask: crate::canvas::ObjectMask,
}

/// An OBJ window's layer: the window copies whose shapes it fills, and what fills them.
pub struct WindowDraw<'a> {
    pub copies: Vec<CloneDraw>,
    pub layer: super::clone_tasks::WindowLayer,
    /// Tasks 80–83's artwork map (512 × 512), when the layer is artwork.
    pub artwork: Option<&'a crate::canvas::Image>,
}

/// `HGSSStatStageEffects.image`: a side's picture and the arrows that scroll inside its shape on `frame`. The
/// window's art lies over black, then the picture blends over it.
pub fn stat_window(
    player: bool,
    rises: bool,
    frame: i64,
    center: (f64, f64),
    artwork: &crate::canvas::Image,
) -> Option<(WindowDraw<'_>, CloneDraw)> {
    let (task, group) = if rises { (80, 0) } else { (81, 1) };
    let layer = super::clone_tasks::window_layer(task, &[group, 0], frame)?;
    let super::clone_tasks::WindowLayer::Artwork { blend, .. } = &layer else {
        return None;
    };
    let copy = |blend| CloneDraw {
        player,
        center,
        pivot: (0.0, 0.0),
        scale: (1.0, 1.0),
        blend,
        tone: None,
        tint: None,
        behind: false,
        mask: Default::default(),
    };
    let over = copy((blend.1, 16));
    let window = WindowDraw {
        copies: vec![copy((16, 0))],
        layer,
        artwork: Some(artwork),
    };
    Some((window, over))
}

/// Opcode 31's BG2 copy of a picture (`HGSSBattleScene.nativeBG2Layer`).
#[derive(Clone, Debug, PartialEq)]
pub struct PictureCopy {
    /// Copies the player's picture (else the opponent's).
    pub player: bool,
    /// The frame whose picture pose places the copy.
    pub position_frame: i64,
    /// Line shifts in DS pixels (Extrasensory, Spite).
    pub rows: Option<Vec<i64>>,
    /// Acid Armor: each line's absolute (x, y) source offsets on the 512 × 512 map, replacing the placement.
    pub lines: Option<Vec<(i64, i64)>>,
    /// BLDALPHA (EVA, EVB) over the layers below.
    pub blend: (i64, i64),
    /// Spite darkens the copy's palette by 8/16 and draws it over the pictures.
    pub spite: bool,
    /// Nightmare's WIN0 (left, right, top, bottom) in DS pixels: the copy shows only inside it.
    pub window: Option<(i64, i64, i64, i64)>,
}

/// One move sprite to draw (`HGSSBattleScene.spriteCommands`), in points.
pub struct SpriteDraw<'a> {
    pub image: &'a crate::canvas::Image,
    /// The cell's top-left relative to `position`, before the transform.
    pub origin: (f64, f64),
    pub size: (f64, f64),
    pub position: (f64, f64),
    pub pivot: (f64, f64),
    pub scale: (f64, f64),
    pub rotation: f64,
    /// (EVA, EVB) of the OBJ blend; (16, 0) is opaque.
    pub blend: (i64, i64),
    pub tint: Option<(i64, f64)>,
    pub behind_actor: bool,
}

impl Effects {
    /// Reads `HGSSOriginalMoveEffects.json` under `folder` and simulates every key that has a script.
    pub fn read(folder: &std::path::Path, keys: &[Key]) -> Option<Effects> {
        let catalog: Catalog = serde_json::from_slice(
            &crate::assets::read(folder.join("HGSSOriginalMoveEffects.json")).ok()?,
        )
        .ok()?;
        let programs: HashMap<i64, Program> = catalog
            .programs
            .into_iter()
            .filter_map(|(k, v)| k.parse().ok().map(|k| (k, v)))
            .collect();
        let sprite_catalog = folder
            .parent()
            .and_then(|root| super::sprites::Catalog::read(&root.join("HGSSMoveSprites")));
        let common = if keys.iter().any(|k| k.0 < 0) {
            crate::assets::read(folder.join("HGSSCommonBattleAnimations.json"))
                .ok()
                .and_then(|bytes| read_scripts(&bytes))
                .unwrap_or_default()
        } else {
            HashMap::new()
        };
        let playbacks: HashMap<Key, MovePlayback> = keys
            .iter()
            .filter_map(|&key| {
                let scripts = if key.0 < 0 { &common } else { &catalog.scripts };
                let script = scripts.get(&key.0.abs().to_string())?;
                Some((
                    key,
                    MovePlayback::with_variant(
                        script,
                        &programs,
                        key.1,
                        key.2,
                        1,
                        sprite_catalog.as_ref(),
                    ),
                ))
            })
            .collect();
        let mut names: Vec<String> = playbacks
            .values()
            .flat_map(|p| {
                p.programs
                    .values()
                    .flat_map(|g| g.textures.clone())
                    .collect::<Vec<_>>()
            })
            .collect();
        names.sort();
        names.dedup();
        let events: Vec<&super::backgrounds::Event> = playbacks
            .values()
            .flat_map(|p| p.script.backgrounds.iter())
            .collect();
        let backgrounds = folder
            .parent()
            .filter(|_| !events.is_empty())
            .and_then(|root| {
                super::backgrounds::Backgrounds::read(&root.join("HGSSBattleBackgrounds"), &events)
            });
        // Only the cell pictures of the resources these moves' sprite tasks name.
        let sprites = sprite_catalog.map(|catalog| {
            let mut images = HashMap::new();
            if let Some(root) = folder.parent() {
                for task in playbacks.values().flat_map(|p| &p.script.tasks) {
                    let Some(resource) = catalog.resource(&task.sprite_resources) else {
                        continue;
                    };
                    for cell in resource.sequences.iter().flat_map(|s| &s.frames) {
                        if !images.contains_key(&cell.image)
                            && let Some(image) = crate::canvas::Image::load(
                                &root
                                    .join("HGSSMoveSprites")
                                    .join(format!("{}.png", cell.image)),
                            )
                        {
                            images.insert(cell.image.clone(), image);
                        }
                    }
                }
            }
            (catalog, images)
        });
        // Tasks 80–83 fill their window with one of four artwork maps.
        let windows = folder
            .parent()
            .map(|root| {
                playbacks
                    .values()
                    .flat_map(|p| &p.script.tasks)
                    .filter(|t| !t.sprite && (80..=83).contains(&t.id))
                    .filter_map(|t| t.arguments.first().copied())
                    .filter(|g| (0..4).contains(g))
                    .collect::<std::collections::BTreeSet<_>>()
                    .into_iter()
                    .filter_map(|g| {
                        let path = root
                            .join("HGSSNativeWindowArtwork")
                            .join(format!("native-window-{g}.png"));
                        Some((g, crate::canvas::Image::load(&path)?))
                    })
                    .collect()
            })
            .unwrap_or_default();
        #[derive(serde::Deserialize)]
        struct Flags {
            flags: Vec<i64>,
        }
        let flags = folder
            .parent()
            .and_then(|root| crate::assets::read(root.join("HGSSMovePresentationFlags.json")).ok())
            .and_then(|bytes| serde_json::from_slice::<Flags>(&bytes).ok())
            .map_or_else(Vec::new, |f| f.flags);
        Some(Effects {
            flags,
            windows,
            sprites,
            backgrounds,
            textures: std::cell::RefCell::new(super::raster::Textures::preloaded(folder, &names)),
            playbacks,
        })
    }

    fn flag(&self, key: Key) -> Option<i64> {
        self.flags
            .get(usize::try_from(key.0).ok().filter(|id| *id > 0)?)
            .copied()
    }

    /// The HP bars are off during this move's animation, unless bit 0x40 keeps them.
    pub fn hides_hud(&self, key: Key) -> bool {
        self.flag(key).is_some_and(|f| f & 0x40 == 0)
    }

    /// Bit 0x80 takes the pictures' shadows away for the whole animation.
    pub fn hides_shadow(&self, key: Key) -> bool {
        self.flag(key).is_some_and(|f| f & 0x80 != 0)
    }

    /// Opcodes 68 and 69: which picture the acting side shows on `frame` (`HGSSMovePictureTracks`), when the move
    /// swaps it.
    pub fn actor_picture(&self, key: Key, frame: i64) -> Option<super::picture_tasks::Choice> {
        let p = self.playbacks.get(&key)?;
        let events = &p.script.pictures;
        events.iter().any(|e| e.opcode == 68).then(|| {
            super::picture_tasks::frame(events, frame, p.actor_is_player, p.target_is_actor).actor
        })
    }

    /// The animation's length in frames; `None` when the move has no original script.
    pub fn duration(&self, key: Key) -> Option<i64> {
        self.playbacks.get(&key).map(MovePlayback::duration)
    }

    /// The pictures' task transforms as (player, opponent).
    pub fn pictures(
        &self,
        key: Key,
        frame: i64,
        shadow: (i64, i64),
        foot: (Option<f64>, Option<f64>),
    ) -> Option<super::visuals::Sides> {
        Some(self.playbacks.get(&key)?.pictures(frame, shadow, foot))
    }

    /// The move's background on original `frame` over the battle background map `base`, when it shows one
    /// (`HGSSBattleScene.sourceBackground`); `shake`, `fade` and `grayscale` as `Backgrounds::render` takes them.
    pub fn background(
        &self,
        key: Key,
        frame: i64,
        base: &crate::canvas::Image,
        shake: (f64, f64),
        fade: Option<(u16, i64)>,
        grayscale: bool,
    ) -> Option<Vec<u32>> {
        let playback = self.playbacks.get(&key)?;
        let backgrounds = self.backgrounds.as_ref()?;
        // ponytail: the capture's repeated scroll step before a sprite-system load (opcode 56) is not
        // reproduced; the script VM does not record opcode 56 (a clone-system load).
        let sample = backgrounds.sample(
            &playback.script.backgrounds,
            frame,
            playback.actor_is_player,
            playback.target_is_actor,
        )?;
        let raster = self.raster(key, frame);
        Some(backgrounds.render(&sample, base, shake, fade, grayscale, raster.as_deref()))
    }

    /// Native 76's BG3 line shifts (DS) on original `frame`, while it writes them.
    pub fn raster(&self, key: Key, frame: i64) -> Option<Vec<i64>> {
        let task = self
            .playbacks
            .get(&key)?
            .script
            .tasks
            .iter()
            .rfind(|t| !t.sprite && t.id == 76 && t.frame <= frame)?;
        super::backgrounds::raster(&task.arguments, frame - task.frame)
    }

    /// The move's sprites on original `frame`, back to front (`HGSSBattleScene.spriteCommands`).
    /// `pictures` are the (player, opponent) picture points (`HGSSPokemonPictureMetadata.picturePoint`).
    // ponytail: the double-size affine OBJ cases (water column tiles, Mean Look's face) draw as one cell.
    pub fn sprites(
        &self,
        key: Key,
        frame: i64,
        pictures: (Option<crate::canvas::Point>, Option<crate::canvas::Point>),
    ) -> Vec<SpriteDraw<'_>> {
        let (Some(playback), Some((catalog, images))) = (self.playbacks.get(&key), &self.sprites)
        else {
            return Vec::new();
        };
        let player = playback.actor_is_player;
        let actor = if player {
            (128.0, 224.0)
        } else {
            (384.0, 96.0)
        };
        let target = if playback.target_is_actor {
            actor
        } else if player {
            (384.0, 96.0)
        } else {
            (128.0, 224.0)
        };
        let (actor_picture, target_picture) = if player {
            pictures
        } else {
            (pictures.1, pictures.0)
        };
        let tasks = &playback.script.tasks;
        let mut result = Vec::new();
        for task in tasks.iter().filter(|t| t.sprite) {
            let Some(resource) = catalog.resource(&task.sprite_resources) else {
                continue;
            };
            let animation = resource.duration(0);
            let sequence = |s: usize| resource.duration(s);
            // These tasks delete their sprite before the frame's OAM is built (moves 81, 226, 265, 269, 306, 337).
            if [1, 13, 19, 22, 25].contains(&task.id)
                && super::sprites::duration(task, animation, &sequence, 0)
                    .is_some_and(|life| frame - task.frame >= life)
            {
                continue;
            }
            let seed = if task.id == 23 {
                super::sprites::INGRAIN_SEED
            } else {
                0
            };
            // `MovePlayback.spritePoints`: these tasks anchor on the raw picture points, the rest on fixed ones.
            let (actor, target) = match task.id {
                5 | 6 | 7 | 10 | 12 | 15 | 17 | 24 => (
                    actor_picture.unwrap_or(actor),
                    target_picture.unwrap_or(target),
                ),
                23 => ((actor_picture.map_or(actor.0, |p| p.0), actor.1), target),
                _ => (actor, target),
            };
            let mut samples = super::sprites::samples(
                task, frame, actor, target, player, animation, &sequence, seed, tasks,
            );
            // Lower OAM slots win ties; draws go back to front.
            if [1, 2, 5, 12, 20, 21].contains(&task.id) {
                samples.reverse();
            }
            // Ingrain roots: the y+0 pair covers the y+4 pair on the player side, the reverse on the opponent's.
            if task.id == 23 && samples.len() == 4 {
                let order = if player { [3, 1, 2, 0] } else { [0, 2, 3, 1] };
                samples = order.iter().map(|&i| samples[i].clone()).collect();
            }
            for sample in samples {
                let Some(cell) = resource.frame(sample.tick, sample.sequence) else {
                    continue;
                };
                let Some(image) = images.get(&cell.image) else {
                    continue;
                };
                let a = (sample.opacity * 16.0).round() as i64;
                result.push(SpriteDraw {
                    image,
                    origin: ((cell.origin_x * 2) as f64, (cell.origin_y * 2) as f64),
                    size: ((cell.width * 2) as f64, (cell.height * 2) as f64),
                    position: sample.position,
                    pivot: sample.pivot,
                    scale: sample.scale,
                    rotation: sample.rotation,
                    blend: sample.blend.unwrap_or((a, 16 - a)),
                    tint: sample.tint.filter(|t| t.1 > 0.0),
                    behind_actor: sample.behind_actor,
                });
            }
        }
        result
    }

    /// The move's copies of the pictures on original `frame`, back to front, for the (player, opponent)
    /// `battlers`; `shadow` as `pictures` takes it.
    // ponytail: a copy shows its side's current picture, not the one copied at its creation (Transform).
    pub fn clones(
        &self,
        key: Key,
        frame: i64,
        shadow: (i64, i64),
        battlers: (super::clones::Battler, super::clones::Battler),
    ) -> Vec<CloneDraw> {
        let Some(playback) = self.playbacks.get(&key) else {
            return Vec::new();
        };
        // `ghostCommands` come first in the front list, behind the copies.
        let actor = if playback.actor_is_player {
            battlers.0
        } else {
            battlers.1
        };
        let mut result: Vec<CloneDraw> = playback
            .script
            .tasks
            .iter()
            .filter(|t| !t.sprite && (t.id == 7 || t.id == 22))
            .flat_map(|t| {
                super::clone_tasks::ghosts(t.id, frame - t.frame, playback.actor_is_player)
            })
            .map(|ghost| {
                // ov07_02222674's foot correction keeps the scaled copy standing on the picture's foot.
                let distance = actor.foot.unwrap_or(40.0);
                let delta = ((2.0 * distance * (1.0 - ghost.foot_scale) + 0.5).floor() as i64) / 2;
                CloneDraw {
                    player: playback.actor_is_player,
                    center: (
                        actor.center.0 + ghost.offset.0,
                        actor.center.1 + (delta * 2) as f64 + ghost.offset.1,
                    ),
                    pivot: (0.0, 0.0),
                    scale: (ghost.scale, ghost.scale),
                    blend: ghost.blend,
                    tone: ghost.tone,
                    tint: None,
                    behind: false,
                    mask: crate::canvas::ObjectMask::default(),
                }
            })
            .collect();
        result.extend(self.copies(playback, frame, shadow, battlers, false));
        result
    }

    /// The drawn copies, or with `windows` only the OBJ-window copies.
    fn copies(
        &self,
        playback: &MovePlayback,
        frame: i64,
        shadow: (i64, i64),
        battlers: (super::clones::Battler, super::clones::Battler),
        windows: bool,
    ) -> Vec<CloneDraw> {
        if playback.script.clones.is_empty()
            || !super::clones::is_drawn(&playback.script.tasks, frame)
        {
            return Vec::new();
        }
        let player = playback.actor_is_player;
        let poses = std::cell::RefCell::new(HashMap::new());
        let pose_at = |time: i64| {
            *poses.borrow_mut().entry(time).or_insert_with(|| {
                let sides = playback.pictures(time, shadow, (battlers.0.foot, battlers.1.foot));
                let side =
                    |b: super::clones::Battler, offset: (f64, f64), back| super::clones::Pose {
                        center: (b.center.0 + offset.0, b.center.1 + offset.1),
                        back,
                        foot: b.foot,
                        shadow: b.shadow,
                    };
                let (mine, theirs) = (
                    side(battlers.0, sides.0.offset, true),
                    side(battlers.1, sides.1.offset, false),
                );
                let (actor, other) = if player {
                    (mine, theirs)
                } else {
                    (theirs, mine)
                };
                super::clones::Context {
                    actor_is_player: player,
                    actor,
                    target: if playback.target_is_actor {
                        actor
                    } else {
                        other
                    },
                    target_is_actor: playback.target_is_actor,
                    facing: if playback.target_is_actor {
                        None
                    } else if player {
                        battlers.1.flipped_offset
                    } else {
                        battlers.0.flipped_offset
                    },
                    seed: 0,
                }
            })
        };
        let mut samples: Vec<_> = super::clones::samples(&playback.script.clones, frame, &pose_at)
            .into_iter()
            .filter(|s| s.visible)
            .collect();
        samples.sort_by(|a, b| {
            b.draw_priority
                .cmp(&a.draw_priority)
                .then(b.slot.cmp(&a.slot))
        });
        samples
            .into_iter()
            .filter(|s| s.object_window == windows)
            .map(|s| CloneDraw {
                player: s.actor == player,
                tone: s.tone,
                tint: s.tint.filter(|t| t.1 > 0.0),
                center: s.center,
                pivot: s.pivot,
                scale: s.scale,
                blend: s.blend.unwrap_or((16, 0)),
                behind: s.bg_priority > 1,
                mask: crate::canvas::ObjectMask {
                    mosaic: s.mosaic,
                    hidden: s.hidden,
                },
            })
            .collect()
    }

    /// `HGSSBattleScene.brightness`: the white brightness (0…1) on original `frame` and the planes it
    /// lightens (1 BG0, 4 BG2, 8 BG3, 16 OBJ, 32 backdrop).
    pub fn brightness(&self, key: Key, frame: i64) -> (f64, i64) {
        let Some(playback) = self.playbacks.get(&key) else {
            return (0.0, 0);
        };
        // Sprite task 11 lightens BG0, BG2 and BG3 from callback 83.
        if let Some(age) = playback
            .script
            .tasks
            .iter()
            .filter(|t| t.sprite && t.id == 11)
            .map(|t| frame - t.frame)
            .rfind(|age| (83..99).contains(age))
        {
            let value = if age < 91 {
                (age - 82) * 2
            } else {
                (14 - (age - 91) * 2).max(0)
            };
            return (value as f64 / 16.0, 0xD);
        }
        playback
            .script
            .brightness
            .iter()
            .rfind(|(start, _)| *start <= frame)
            .and_then(|&(start, count)| super::clone_tasks::brightness(count, frame - start))
            .map_or((0.0, 0), |v| (v as f64 / 16.0, 0x3C))
    }

    /// The BG2 picture copy on original `frame`; `points` are the (player, opponent) picture points and
    /// `shadow` their shadow heights (DS).
    pub fn picture_copy(
        &self,
        key: Key,
        frame: i64,
        points: (crate::canvas::Point, crate::canvas::Point),
        shadow: (i64, i64),
    ) -> Option<PictureCopy> {
        let playback = self.playbacks.get(&key)?;
        let player = playback.actor_is_player;
        let active = |id: i64| {
            playback
                .script
                .tasks
                .iter()
                .rfind(|t| {
                    !t.sprite && t.id == id && t.frame <= frame && frame < t.frame + t.duration
                })
                .map(|t| frame - t.frame)
        };
        // Acid Armor copies the actor's picture itself, before any opcode 31 copy.
        if let Some((lines, blend, _)) = active(12).filter(|&age| age < 67).and_then(|age| {
            let (point, height) = if player {
                (points.0, shadow.0)
            } else {
                (points.1, shadow.1)
            };
            super::picture_tasks::acid_armor(age, point, height, player)
        }) {
            return Some(PictureCopy {
                player,
                position_frame: frame,
                rows: None,
                lines: Some(lines),
                blend,
                spite: false,
                window: None,
            });
        }
        let copy = super::picture_tasks::frame(
            &playback.script.pictures,
            frame,
            player,
            playback.target_is_actor,
        )
        .copy?;
        let target_player = if playback.target_is_actor {
            player
        } else {
            !player
        };
        let (point, height) = if target_player {
            (points.0, shadow.0)
        } else {
            (points.1, shadow.1)
        };
        let center = (point.0 / 2.0, point.1 / 2.0 - height as f64);
        let spite = active(20).and_then(|age| super::picture_tasks::spite(age, center));
        let sensory =
            active(37).and_then(|age| super::picture_tasks::extrasensory(age, center, false));
        if spite.as_ref().is_some_and(|s| s.completed) || active(37).is_some_and(|age| age > 53) {
            return None;
        }
        let window = active(79)
            .and_then(|age| super::picture_tasks::nightmare(age, center))
            .and_then(|n| n.window);
        Some(PictureCopy {
            player: if copy.actor { player } else { !player },
            position_frame: copy.position_frame,
            rows: spite
                .as_ref()
                .map(|s| s.rows.clone())
                .or(sensory.map(|s| s.0)),
            lines: None,
            blend: spite.as_ref().map_or((16, 0), |s| s.blend),
            spite: spite.is_some(),
            window,
        })
    }

    /// The OBJ window on original `frame` (`HGSSBattleScene.nativeBG2Layer`), when one is enabled.
    // ponytail: the BG2 scroll (`bg2Offset`) and the artwork's palette bank 8 fades are not applied.
    pub fn window(
        &self,
        key: Key,
        frame: i64,
        shadow: (i64, i64),
        battlers: (super::clones::Battler, super::clones::Battler),
    ) -> Option<WindowDraw<'_>> {
        let playback = self.playbacks.get(&key)?;
        let layer = playback
            .script
            .tasks
            .iter()
            .filter(|t| !t.sprite && frame >= t.frame && frame < t.frame + t.duration.max(1))
            .filter_map(|t| super::clone_tasks::window_layer(t.id, &t.arguments, frame - t.frame))
            .next_back()?;
        let artwork = match &layer {
            super::clone_tasks::WindowLayer::Artwork { group, .. } => {
                Some(self.windows.get(group)?)
            }
            super::clone_tasks::WindowLayer::Battlefield { .. } => None,
        };
        let copies = self.copies(playback, frame, shadow, battlers, true);
        (!copies.is_empty()).then_some(WindowDraw {
            copies,
            layer,
            artwork,
        })
    }

    /// The 256 × 192 particle plane shown on original `frame`: the SPL buffer trails by one tick.
    pub fn plane(&self, key: Key, frame: i64) -> Option<Vec<u32>> {
        let playback = self.playbacks.get(&key)?;
        let shown = frame - 1;
        let samples = playback.presented_samples(shown);
        super::raster::render(
            &samples,
            &playback.programs(),
            &|s| playback.projection(s, shown),
            &[],
            &mut self.textures.borrow_mut(),
        )
    }
}
