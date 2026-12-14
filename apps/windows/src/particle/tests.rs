//! Ported from macOS `HGSSParticleSimulationTests`, `HGSSParticleProjectionTests`,
//! `HGSSParticleCompositorTests` and `HGSSEvolutionSceneTests`.

use super::raster::{DepthTransform, Pixel, pokepic_depth};
use super::*;

fn resources() -> std::path::PathBuf {
    std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../private-assets/apps/macos/Projects/App/Resources")
}

/// The macOS fixture: emitter 1 of program 84 with these defaults (only the fields that matter are set).
fn fixture() -> Emitter {
    Emitter {
        flags: 1 << 14,
        life: 2,
        particle_life: 3,
        base_position: vec![0, 0, 0],
        axis: vec![4096, 0, 0],
        velocity_axis: 4096,
        attenuation: vec![0, 0, 0],
        scale: 1.0,
        alpha: 1.0,
        interval: 1,
        emission_count: 1.0,
        rotation: vec![0, 0, 0],
        air_resistance: 128,
        loop_frames: 1,
        color: 1057,
        aspect_ratio: 4096,
        polygon_offset: vec![0, 0],
        ..Emitter::default()
    }
}

#[test]
fn nitro_fixed_point_normalization_and_quantized_trig() {
    assert_eq!(
        Vector::new(4096.0, 4096.0, 4096.0).normalized(),
        Vector::new(2365.0, 2365.0, 2365.0)
    );
    assert_eq!(
        Vector::new(-32768.0, 16384.0, 4096.0).normalized(),
        Vector::new(-3641.0, 1820.0, 455.0)
    );
    assert_eq!(
        Vector::new(1.0, 1.0, 1.0).normalized(),
        Vector::new(2048.0, 2048.0, 2048.0)
    );
    assert_eq!(fixed_multiply(1.0, 2048.0), 1.0);
    assert_eq!(fixed_multiply(-1.0, 2048.0), 0.0);
    assert!(sine(0) == 0.0 && sine(15) == 0.0 && sine(16) == 6.0);
    assert!(cosine(0) == 4096.0 && sine(16384) == 4096.0);
}

#[test]
fn selected_emitter_starts_at_script_frame_and_uses_native_velocity() {
    let emitter = Emitter {
        delay: 3,
        ..fixture()
    };
    let program = Program {
        textures: vec!["fixture".into()],
        texture_parameters: None,
        emitters: vec![emitter.clone(), emitter],
    };
    let instance = EmitterInstance {
        emitter_index: 1,
        start_frame: 12,
        position_mode: 17,
        ..Default::default()
    };
    let timeline = simulate(&HashMap::from([(0, &program)]), &[instance], 1, 200, None);
    assert!(timeline.frames[..15].iter().all(Vec::is_empty));
    let first = &timeline.frames[15][0];
    assert!(first.emitter == 1 && first.position_mode == 17);
    assert_eq!(first.particle.position, Vector::new(4080.0, 0.0, 0.0));
    let second = timeline.frames[16]
        .iter()
        .find(|s| s.particle.age == 2)
        .expect("second frame");
    assert_eq!(second.particle.position, Vector::new(8160.0, 0.0, 0.0));
    assert!(timeline.frames.iter().flatten().all(|s| s.emitter == 1));
    assert!(timeline.frames.last().is_some_and(Vec::is_empty));
}

#[test]
fn polygon_ids_advance_across_frames_and_reset_with_manager_generation() {
    let emitter = Emitter {
        life: 1,
        particle_life: 8,
        ..fixture()
    };
    let program = Program {
        textures: vec!["fixture".into()],
        texture_parameters: None,
        emitters: vec![emitter],
    };
    let instances = [
        EmitterInstance {
            manager_generation: 1,
            destroy_frame: Some(2),
            ..Default::default()
        },
        EmitterInstance {
            manager_generation: 2,
            start_frame: 2,
            ..Default::default()
        },
    ];
    let timeline = simulate(&HashMap::from([(0, &program)]), &instances, 1, 200, None);
    let ids = |f: usize| {
        timeline.frames[f]
            .iter()
            .map(|s| s.particle.polygon_id)
            .collect::<Vec<_>>()
    };
    assert_eq!(ids(0), [6]);
    assert_eq!(ids(1), [7]);
    assert_eq!(ids(2), [6]);
}

#[test]
fn original_camera_origin_and_world_pixel_scale() {
    let projection = Projection::default();
    assert_eq!(projection.project(Vector::default()), Some((256.0, 192.0)));
    assert_eq!(
        projection.project(Vector::new(4096.0, 4096.0, 0.0)),
        Some((304.0, 144.0))
    );
    assert_eq!(projection.pixels_per_world_unit(0.0), Some(48.0));
    assert_eq!(
        projection
            .project(Vector::new(4096.0, 0.0, 8192.0))
            .map(|p| p.0),
        Some(352.0)
    );
    assert_eq!(
        projection
            .project(Vector::new(4096.0, 0.0, -8192.0))
            .map(|p| p.0),
        Some(288.0)
    );
    assert_eq!(projection.project(Vector::new(0.0, 0.0, 16384.0)), None);
    assert_eq!(
        projection.project(Vector::new(0.0, 0.0, -4_096_000.0)),
        None
    );
    let orthographic = Projection {
        perspective: false,
        camera: None,
    };
    assert_eq!(
        orthographic
            .project(Vector::new(4096.0, 0.0, 8192.0))
            .map(|p| p.0),
        Some(304.0)
    );
}

#[test]
fn billboard_and_polygon_quads_round_like_the_source() {
    let projection = Projection::default();
    let close = |a: (f64, f64), b: (f64, f64)| (a.0 - b.0).abs() < 1e-5 && (a.1 - b.1).abs() < 1e-5;
    let rotated = projection
        .quad(&Quad {
            rotation: 16384.0,
            ..Quad::default()
        })
        .expect("rotated billboard");
    assert!(close(rotated[0], (208.0, 240.0)));
    let vertical = projection
        .quad(&Quad {
            velocity: Vector::new(0.0, 4096.0, 0.0),
            draw_type: 1,
            dbb_scale: 4096,
            ..Quad::default()
        })
        .expect("directional billboard");
    assert_eq!((vertical[0], vertical[2]), ((208.0, 96.0), (304.0, 288.0)));
    let solar_beam = projection
        .quad(&Quad {
            velocity: Vector::new(0.0, 76.0, 0.0),
            base_scale: 13643.0 / 4096.0,
            animation_scale: 1827.0 / 4096.0,
            draw_type: 1,
            ..Quad::default()
        })
        .expect("solar beam");
    assert_eq!(solar_beam[0], (184.69140625, 120.69140625));
    assert_eq!(solar_beam[2], (327.30859375, 263.30859375));
    let diagonal = projection
        .quad(&Quad {
            base_scale: 13643.0 / 4096.0,
            animation_scale: 1827.0 / 4096.0,
            rotation: 8192.0,
            ..Quad::default()
        })
        .expect("rotated scale");
    assert_eq!(
        (diagonal[0], diagonal[2]),
        ((155.171875, 192.0), (356.828125, 192.0))
    );
    let flat = projection
        .quad(&Quad {
            draw_type: 2,
            ..Quad::default()
        })
        .expect("polygon");
    assert_eq!(flat[0], (208.0, 144.0));
    let edge_on = projection
        .quad(&Quad {
            draw_type: 2,
            rotation: 16384.0,
            ..Quad::default()
        })
        .expect("rotated polygon");
    assert!(close(edge_on[0], (256.0, 128.0)) && (edge_on[1].1 - 153.6).abs() < 1e-5);
    let ground = projection
        .quad(&Quad {
            draw_type: 2,
            reference_plane: 1,
            ..Quad::default()
        })
        .expect("ground polygon");
    assert!(ground.iter().all(|p| p.1 == 192.0) && ground[0].0 == 192.0);
    assert!((ground[2].0 - 294.4).abs() < 1e-5);
    assert!(
        projection
            .quad(&Quad {
                draw_type: 3,
                ..Quad::default()
            })
            .is_none()
    );
}

#[test]
fn compositor_depth_and_blending_follow_the_ds() {
    let (red, blue): (u32, u32) = (63 | (31 << 24), (63 << 16) | (31 << 24));
    let mut pixel = Pixel::default();
    assert!(pixel.plot(red, 100, 6, true, false));
    assert!(!pixel.plot(blue, 200, 7, true, false));
    assert!(pixel.plot(blue, 50, 7, true, false));
    let mut pixel = Pixel::default();
    assert!(!pixel.plot(63, 10, 6, true, false));
    assert_eq!(pixel.depth, 0xFF_FFFF);
    // Translucent fragments keep the opaque depth and skip a repeated polygon ID.
    let mut pixel = Pixel::default();
    pixel.plot(blue, 1000, 6, true, false);
    let translucent_red: u32 = 63 | (15 << 24);
    assert!(pixel.plot(translucent_red, 100, 7, true, false));
    assert!(pixel.depth == 1000 && pixel.translucent_id == 7);
    assert!(!pixel.plot(translucent_red, 90, 7, true, false));
    assert!(pixel.plot(translucent_red, 90, 8, true, false));
    // An opaque write keeps the last translucent polygon ID.
    let mut pixel = Pixel::default();
    pixel.plot(translucent_red, 300, 3, true, false);
    pixel.plot(blue, 200, 52, true, false);
    assert!(!pixel.plot(translucent_red, 100, 3, true, false) && pixel.color == blue);
    // The blend weighs alpha + 1 and keeps the larger alpha.
    let mut pixel = Pixel::default();
    pixel.plot((63 << 16) | (8 << 24), 200, 6, true, false);
    pixel.plot(63 | (15 << 24), 100, 7, true, false);
    assert_eq!(pixel.color, 31 | (31 << 16) | (15 << 24));
    // An equal-depth front face replaces an opaque back face only.
    let mut pixel = Pixel::default();
    pixel.plot(red, 100, 6, false, false);
    assert!(pixel.plot(blue, 100, 7, true, false));
    assert!(!pixel.plot(red, 100, 8, true, false));
    let perspective = DepthTransform::new(4096.0, 3_686_400.0, true);
    assert!(perspective.project(-4096.0) < perspective.project(-16384.0));
    assert!(perspective.project(-16384.0) < perspective.project(-3_686_400.0));
    assert_eq!(perspective.project(-16384.0) & 511, 0);
    assert_eq!(pokepic_depth(-512), 0xBF_FE00);
}

/// `originalParticleProgramDrivesTheSceneLengthsAndRendersEveryPhase`: the swirl lasts until its last emitter
/// dies and the finale until emitter 12 ends; the Windows timeline's constants are these lengths.
#[test]
fn evolution_particles_give_the_scene_lengths_and_draw() {
    let Ok(bytes) =
        std::fs::read(resources().join("HGSSEvolutionArtwork/HGSSEvolutionEffects.json"))
    else {
        return;
    };
    let lengths = crate::ui::evolution::Particles::from_manifest(&bytes).expect("manifest");
    assert_eq!(lengths.swirl_length, crate::ui::evolution::SWIRL_LENGTH);
    assert_eq!(lengths.finale_length, crate::ui::evolution::FINALE_LENGTH);
    assert!(!lengths.samples(10).is_empty());
    let mut textures = raster::Textures::new(resources().join("HGSSEvolutionArtwork"));
    let programs = HashMap::from([(0, &lengths.program)]);
    let plane = raster::render(
        lengths.samples(60),
        &programs,
        &|_| Projection::orthographic(),
        &[],
        &mut textures,
    )
    .expect("a frame with particles");
    assert!(plane.iter().filter(|p| *p >> 24 != 0).count() > 50);
}

fn move_playback(id: i64, actor_is_player: bool) -> Option<moves::MovePlayback> {
    let bytes =
        std::fs::read(resources().join("HGSSMoveEffects/HGSSOriginalMoveEffects.json")).ok()?;
    let catalog: moves::Catalog = serde_json::from_slice(&bytes).ok()?;
    let programs: HashMap<i64, Program> = catalog
        .programs
        .into_iter()
        .filter_map(|(k, v)| k.parse().ok().map(|k| (k, v)))
        .collect();
    let script = catalog.scripts.get(&id.to_string())?;
    Some(moves::MovePlayback::new(
        script,
        &programs,
        actor_is_player,
        1,
    ))
}

/// `HGSSOriginalMovePlaybackTests.sourceParticleOrderAndTailsAreUsedRatherThanEverySPAEmitter`.
#[test]
fn move_scripts_pick_the_source_emitters_in_order() {
    let Some(fire) = move_playback(53, true) else {
        return;
    };
    let order: Vec<usize> = fire
        .script
        .emitters
        .iter()
        .map(|e| e.emitter_index)
        .collect();
    assert_eq!(order, [1, 0]);
    assert_eq!(
        fire.script.emitters[1].frame - fire.script.emitters[0].frame,
        52
    );
    assert!(fire.duration() >= fire.motion.duration() as i64);
    let water = move_playback(55, true).expect("55");
    assert_eq!(
        water
            .script
            .emitters
            .iter()
            .map(|e| e.emitter_index)
            .collect::<Vec<_>>(),
        [2, 0, 1]
    );
    let enemy = move_playback(55, false).expect("55 enemy");
    assert_eq!(
        enemy
            .script
            .emitters
            .iter()
            .map(|e| e.emitter_index)
            .collect::<Vec<_>>(),
        [5, 0, 1]
    );
}

/// `orbitingEmitterDeletesBeforeUpdatingItsCompletedOrbit`: native seed 1 draws 232 particles at tick 72.
#[test]
fn orbiting_emitter_matches_the_native_particle_count() {
    for side in [true, false] {
        let Some(receipt) = move_playback(463, side) else {
            return;
        };
        assert_eq!(receipt.motion.frames[72].len(), 232, "side {side}");
    }
}

/// `bulletSeedDeletesTravelEmittersBeforeTheirFinalParticleUpdate`: the pinned SPL seed-1 trace.
#[test]
fn bullet_seed_matches_the_native_random_trace() {
    let Some(receipt) = move_playback(331, true) else {
        return;
    };
    let mut expected: u32 = 1;
    for _ in 0..146 {
        expected = expected.wrapping_mul(0x5eedf715).wrapping_add(0x1b0cb173);
    }
    assert_eq!(receipt.motion.random_states[18], expected);
    assert_eq!(
        receipt.motion.frames[20]
            .first()
            .map(|s| s.particle.rotation),
        Some(33965.0)
    );
}

/// The shiny sparkle (common animation 11) runs and draws on both sides.
#[test]
fn shiny_sparkle_draws_on_both_sides() {
    let Some(sparkle) = moves::Sparkle::read(&resources().join("HGSSMoveEffects"), [true, true])
    else {
        return;
    };
    for player in [true, false] {
        let duration = sparkle.duration(player).expect("duration");
        assert!(duration > 20);
        assert!((1..duration).any(|f| {
            sparkle
                .plane(player, f)
                .is_some_and(|p| p.iter().any(|v| v >> 24 != 0))
        }));
    }
}

#[test]
#[ignore]
fn time_every_move_playback() {
    let bytes =
        std::fs::read(resources().join("HGSSMoveEffects/HGSSOriginalMoveEffects.json")).unwrap();
    let t = std::time::Instant::now();
    let catalog: moves::Catalog = serde_json::from_slice(&bytes).unwrap();
    let programs: HashMap<i64, Program> = catalog
        .programs
        .into_iter()
        .filter_map(|(k, v)| k.parse().ok().map(|k| (k, v)))
        .collect();
    eprintln!("parse {:?}", t.elapsed());
    let mut worst = (std::time::Duration::ZERO, String::new());
    let all = std::time::Instant::now();
    for (id, script) in &catalog.scripts {
        let t = std::time::Instant::now();
        let p = moves::MovePlayback::new(script, &programs, true, 1);
        let e = t.elapsed();
        if e > worst.0 {
            worst = (e, format!("{id} dur {}", p.duration()));
        }
    }
    eprintln!(
        "all {} in {:?}, worst {:?} {}",
        catalog.scripts.len(),
        all.elapsed(),
        worst.0,
        worst.1
    );
}

fn task(frame: i64, id: i64, arguments: &[i64]) -> script::TaskEvent {
    script::TaskEvent {
        frame,
        id,
        arguments: arguments.to_vec(),
        duration: 0,
        sprite: false,
        emitter_event_index: None,
        ..script::TaskEvent::default()
    }
}

fn visual(tasks: &[script::TaskEvent], at: i64, player: bool, self_target: bool) -> visuals::Frame {
    visuals::frame(tasks, at, player, self_target, (None, None), (0, 0))
}

/// `nativeShakeInitializesBeforeFirstStepAndSupportsAllBattlerSelector`.
#[test]
fn shakes_start_after_their_constructor_and_keep_an_earlier_base() {
    let shake = task(0, 36, &[2, 0, 3, 1, 320]);
    assert_eq!(visuals::duration(36, &shake.arguments), Some(13));
    assert_eq!(
        visual(std::slice::from_ref(&shake), 0, true, false).actor_offset,
        (0.0, 0.0)
    );
    let first = visual(std::slice::from_ref(&shake), 2, true, false);
    assert_eq!((first.actor_offset.0, first.target_offset.0), (4.0, 4.0));
    assert_eq!(
        visual(std::slice::from_ref(&shake), 8, true, false)
            .actor_offset
            .0,
        -4.0
    );
    assert_eq!(visual(&[shake], 11, true, false).actor_offset, (0.0, 0.0));
    let earlier = task(0, 36, &[1, 0, 1, 2, 264]);
    let later = task(5, 36, &[4, 0, 1, 1, 264]);
    let base = visual(std::slice::from_ref(&earlier), 4, true, false)
        .target_offset
        .0;
    assert_ne!(base, 0.0);
    assert_eq!(
        visual(&[earlier.clone(), later.clone()], 7, true, false)
            .target_offset
            .0,
        visual(std::slice::from_ref(&later), 7, true, false)
            .target_offset
            .0
            + base
    );
    assert_eq!(
        visual(&[earlier, later], 30, true, false).target_offset.0,
        base
    );
    assert_eq!(
        visual(&[task(0, 36, &[2, 0, 3, 1, 514])], 1, true, false).actor_offset,
        (0.0, 0.0)
    );
}

/// `native34FixedRoleStillTintsOtherPictureForASelfTargetingMove`.
#[test]
fn a_fixed_role_tint_reaches_the_other_picture_of_a_self_targeting_move() {
    let tint = task(0, 34, &[0x808, 0, 1, 0, 16, 60]);
    let player = visual(std::slice::from_ref(&tint), 17, true, true);
    assert_eq!(player.actor_tint, None);
    assert_eq!(player.target_tint.map(|t| t.amount), Some(1.0));
    let opponent = visual(&[tint], 17, false, true);
    assert_eq!(opponent.actor_tint.map(|t| t.amount), Some(1.0));
    assert_eq!(opponent.target_tint, None);
}

/// `taskTransformsAreReversibleAndReducedMotionIsStatic`.
#[test]
fn linear_moves_write_absolute_positions_and_mirror_for_the_opponent() {
    let tasks = [
        task(0, 57, &[4, 14, -8, 258]),
        task(6, 57, &[4, -14, 8, 258]),
    ];
    assert_eq!(visual(&tasks, 3, true, false).actor_offset, (28.0, -16.0));
    assert_eq!(visual(&tasks, 10, true, false).actor_offset, (0.0, 0.0));
    assert_eq!(visual(&tasks, 3, false, false).actor_offset.0, -28.0);
}

/// `affineUsesSourceFirstUpdateAndPackedDurations` and `affineHonorsPackedHoldAndRepeats`.
#[test]
fn the_affine_stretch_follows_the_source_steps() {
    let args = [258, 100, 120, 100, 80, 100, 1, 327685];
    let steps = visuals::affine(&args).expect("affine");
    assert_eq!(steps[0].scale, (266.0 / 256.0, 266.0 / 256.0));
    assert!(!steps[0].anchors_feet);
    assert!(steps[1].scale.0 > 1.0 && steps[1].scale.1 < 1.0 && steps[1].anchors_feet);
    assert_eq!(steps.len(), 13);
    assert_eq!(steps[12].scale, (1.0, 1.0));
    let once = [264, 100, 70, 100, 100, 100, 1, 327685];
    let mut held = once;
    held[6] = (20 << 16) | 1;
    let mut twice = once;
    twice[6] = 2;
    let len = |a: &[i64]| visuals::duration(42, a);
    assert_eq!(len(&held), len(&once).map(|l| l + 20));
    assert_eq!(len(&twice), Some(25));
    assert_eq!(len(&[1]), None);
}

/// Tackle's script lunges the attacker toward the target (task 57) and Thunderbolt shakes and tints it (36, 34).
#[test]
fn real_move_scripts_move_and_tint_the_pictures() {
    let keys = [(33, true, 0), (33, false, 0), (85, true, 0)];
    let effects =
        moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys).expect("catalog");
    let at = |key, frame| {
        effects
            .pictures(key, frame, (0, 0), (None, None))
            .expect("script")
    };
    assert_eq!(at(keys[0], 5).0.offset, (28.0, -16.0));
    assert_eq!(at(keys[1], 5).1.offset, (-28.0, 16.0));
    assert_eq!(at(keys[0], 20), Default::default());
    // Thunderbolt waits for its background fade (task 33) before striking.
    let (_, struck, _) = at(keys[2], 30);
    assert_eq!(struck.offset, (2.0, 0.0));
    assert_eq!(struck.tint.map(|t| t.amount), Some(0.3125));
}

/// Explosion fades the background white (task 33), then shakes it (task 68).
#[test]
fn explosion_fades_and_shakes_the_background() {
    let key = (153, true, 0);
    let effects =
        moves::Effects::read(&resources().join("HGSSMoveEffects"), &[key]).expect("catalog");
    let at = |frame| {
        effects
            .pictures(key, frame, (0, 0), (None, None))
            .expect("script")
            .2
    };
    assert_eq!(at(40), Default::default());
    let white = at(55);
    assert_eq!(
        white.tint.map(|t| (t.rgb555, t.amount)),
        Some((32767, 15.0 / 16.0))
    );
    assert_eq!(white.offset, (0.0, 0.0));
    assert_eq!(at(82).offset, (16.0, 16.0));
    assert_eq!(at(85).offset, (-16.0, -16.0));
    assert_eq!(at(115).offset, (0.0, 0.0));
}

/// `MOVE_BG_PNG=<folder>` writes moves' own backgrounds mid-animation over the battle background for review;
/// every one differs from the plain background.
#[test]
fn move_backgrounds_cover_the_battle_background() {
    let keys = [(94, true, 0), (97, true, 0), (63, false, 0)];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let base = crate::canvas::Image::load(
        &resources().join("HGSSBattlefieldArtwork/battlefield-general-0.png"),
    )
    .expect("backdrop");
    for key in keys {
        let duration = effects.duration(key).expect("script");
        let frame = (0..duration)
            .find(|&f| {
                effects
                    .background(key, f, &base, (0.0, 0.0), None, false)
                    .is_some_and(|p| {
                        p.iter().zip(&base.pixels).filter(|(a, b)| a != b).count() > 10_000
                    })
            })
            .map(|f| f + 24);
        let frame = frame.unwrap_or_else(|| panic!("move {} shows no background", key.0));
        let pixels = effects
            .background(key, frame, &base, (0.0, 0.0), None, false)
            .unwrap();
        let Some(folder) = std::env::var_os("MOVE_BG_PNG") else {
            continue;
        };
        let file = std::fs::File::create(
            std::path::Path::new(&folder).join(format!("move-bg-{}.png", key.0)),
        )
        .unwrap();
        let mut encoder = png::Encoder::new(file, 256, 192);
        encoder.set_color(png::ColorType::Rgb);
        let bytes: Vec<u8> = pixels
            .iter()
            .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
            .collect();
        encoder
            .write_header()
            .unwrap()
            .write_image_data(&bytes)
            .unwrap();
    }
}

fn sprite_task(frame: i64, id: i64) -> script::TaskEvent {
    script::TaskEvent {
        sprite: true,
        ..task(frame, id, &[])
    }
}

fn degrees(angle: f64) -> f64 {
    angle * 360.0 / 65536.0
}

/// `HGSSMoveSpriteTracksTests`: the picture halves of sprite tasks 3 (Trick), 5 (Constrict), 6 (Bonemerang),
/// 7 (stretch) and 9 (Grudge's white blend).
#[test]
fn sprite_tasks_move_the_pictures() {
    let at = |id, age| visual(&[sprite_task(0, id)], age, true, false);
    assert_eq!(at(3, 9).actor_scale.1, 179.0 / 256.0);
    assert_eq!(at(5, 18).target_offset.0, 8.0);
    assert_eq!(at(6, 4).actor_offset.0, -32.0);
    assert_eq!(at(6, 39).actor_offset.0, 0.0);
    let stretch = at(7, 12);
    // SDK FX_Div rounds the fx12 increment.
    assert_eq!(stretch.actor_scale, (1.0, 1.5));
    assert_eq!(stretch.target_scale.1, 1.0);
    // The background peaks one frame after the battlers.
    assert_eq!(at(9, 53).background_tint.map(|t| t.amount), Some(0.0));
    assert_eq!(at(9, 53).actor_tint.map(|t| t.amount), Some(14.0 / 16.0));
    assert_eq!(at(9, 55).background_tint.map(|t| t.amount), Some(1.0));
    assert_eq!(at(9, 55).actor_tint.map(|t| t.amount), Some(1.0));
}

/// `nativeBlinkAndTranslationRespectSourceCallbackClocks`.
#[test]
fn blinks_and_translations_keep_the_source_clocks() {
    let blink = task(0, 50, &[2, 0]);
    assert_eq!(visuals::duration(50, &[2, 0]), Some(5));
    let opacity = |tasks: &[script::TaskEvent], at| visual(tasks, at, true, false).actor_opacity;
    assert_eq!(opacity(std::slice::from_ref(&blink), 0), 1.0);
    assert_eq!(opacity(std::slice::from_ref(&blink), 1), 0.0);
    assert_eq!(opacity(std::slice::from_ref(&blink), 4), 1.0);
    let vanish = [task(0, 15, &[]), task(27, 50, &[2, 0])];
    assert_eq!(opacity(&vanish, 27), 0.0);
    assert_eq!(opacity(&vanish, 28), 1.0);
    assert_eq!(opacity(&vanish, 32), 1.0);
    let movement = [task(0, 51, &[3, 8, 264])];
    assert_eq!(visuals::duration(51, &[3, 8, 264]), Some(6));
    for (age, x) in [(0, 0.0), (1, 0.0), (2, -6.0), (8, -18.0)] {
        assert_eq!(visual(&movement, age, true, false).target_offset.0, x);
    }
}

/// `stockpileBodyPreservesSourceShakeAndResetsAffineScale` (the frame half).
#[test]
fn stockpile_shakes_the_actor() {
    let stockpile = [task(0, 53, &[70, 120, 10, 5, 15])];
    assert_eq!(visual(&stockpile, 50, true, false).actor_offset.0, 4.0);
}

/// `charmAndFlailUseSourceRotationPivotsAndIntegerClocks`.
#[test]
fn charm_and_flail_rotate_about_their_pivots() {
    let charm = [task(0, 25, &[0])];
    let peak = visual(&charm, 3, true, false);
    assert_eq!(peak.actor_rotation, degrees(2730.0));
    assert_eq!(peak.actor_pivot, (-32.0, 100.0));
    assert_eq!(peak.actor_offset.1, 4.0);
    assert!(visual(&charm, 9, true, false).actor_rotation < 0.0);
    let flail = [task(0, 27, &[0])];
    assert_eq!(visuals::duration(27, &[0]), Some(34));
    for (age, angle) in [(0, 0.0), (1, -1214.0), (5, 1213.0), (33, 0.0)] {
        assert_eq!(
            visual(&flail, age, true, false).actor_rotation,
            degrees(angle),
            "age {age}"
        );
    }
}

/// `peckRotatesSelectedDefenderWithSourcePivotAndCleanup`.
#[test]
fn peck_rotates_the_defender_about_its_pivot() {
    let peck = [task(0, 4, &[65535, 63714, 2])];
    assert_eq!(visuals::duration(4, &peck[0].arguments), Some(7));
    assert_eq!(visual(&peck, 0, true, false).target_rotation, 0.0);
    let peak = visual(&peck, 2, true, false);
    assert_eq!(peak.target_rotation, degrees(1821.0));
    assert_eq!(peak.target_pivot, (-80.0, 80.0));
    let finish = visual(&peck, 7, true, false);
    assert_eq!(
        (finish.target_rotation, finish.target_pivot),
        (0.0, (0.0, 0.0))
    );
}

/// `submissionLoopsEllipseThenRestoresPoseAndEarthquakeUsesSteppedPhases`.
#[test]
fn submission_loops_and_earthquake_steps() {
    let submission = [task(0, 10, &[7, 10, 2])];
    assert_eq!(visuals::duration(10, &[7, 10, 2]), Some(71));
    assert_eq!(visual(&submission, 0, true, false).actor_offset, (0.0, 0.0));
    assert_eq!(visual(&submission, 1, true, false).actor_offset.0, -38.0);
    assert_eq!(
        visual(&submission, 71, true, false).actor_offset,
        (0.0, 0.0)
    );
    let quake = [task(0, 24, &[0])];
    assert_eq!(visuals::duration(24, &[0]), Some(180));
    let scroll = visual(&quake, 10, true, false);
    assert_eq!(scroll.actor_offset, (0.0, 0.0));
    assert_eq!(scroll.background_offset.0, 24.0);
    assert_eq!(
        scroll.background_tint.map(|t| (t.rgb555, t.amount)),
        Some((0, 10.0 / 16.0))
    );
    let picture = visual(&quake, 11, true, false);
    assert_eq!(
        (picture.actor_offset.0, picture.target_offset.0),
        (24.0, 24.0)
    );
    assert_eq!(picture.background_offset, (0.0, 0.0));
    assert_eq!(visual(&quake, 13, true, false).background_tint, None);
    assert_eq!(
        visual(&quake, 32, true, false)
            .background_tint
            .map(|t| t.rgb555),
        Some(32767)
    );
}

/// `teleportUsesProvidedSourceFootDistanceThenLeavesAndVanishes`.
#[test]
fn teleport_stretches_leaves_and_vanishes() {
    let teleport = [task(0, 15, &[])];
    assert_eq!(visuals::duration(15, &[]), Some(27));
    let at = |age| visuals::frame(&teleport, age, true, false, (Some(30.0), None), (0, 0));
    let stretch = at(11);
    assert_eq!(stretch.actor_scale.1, 459.0 / 256.0);
    assert_eq!(stretch.actor_offset.1, -48.0);
    assert_eq!(at(18).actor_offset.1, -226.0);
    assert_eq!(at(27).actor_opacity, 0.0);
}

/// `taskTransformsAreReversibleAndReducedMotionIsStatic`: Growth (13) enlarges the actor.
#[test]
fn growth_enlarges_the_actor() {
    assert!(visual(&[task(0, 13, &[])], 6, true, false).actor_scale.0 > 1.0);
}

/// `MOVE_SPRITE_PNG=<folder>` writes moves' 2D sprites mid-animation over the battle background for review. Each
/// move's sprite task is drawn, and the script waits for it.
#[test]
fn move_sprites_draw_their_cells() {
    let keys = [
        (132, true, 0),
        (155, true, 0),
        (207, false, 0),
        (338, true, 0),
        // Surf: opcode 79's water column, moved by native task 49.
        (57, true, 0),
        (57, false, 0),
    ];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let base = crate::canvas::Image::load(
        &resources().join("HGSSBattlefieldArtwork/battlefield-general-0.png"),
    )
    .expect("backdrop");
    for key in keys {
        let duration = effects.duration(key).expect("script");
        let frames: Vec<i64> = (0..duration)
            .filter(|&f| !effects.sprites(key, f, (None, None)).is_empty())
            .collect();
        assert!(!frames.is_empty(), "move {} draws no sprite", key.0);
        let frame = frames[frames.len() / 2];
        let mut canvas = crate::canvas::Canvas::new(512, 384, 0xFF00_0000);
        canvas.draw_picture(&base, (0.0, 0.0), (512.0, 384.0), 1.0);
        let before = canvas.pixels.clone();
        for sprite in effects.sprites(key, frame, (None, None)) {
            canvas.draw_object(
                sprite.image,
                sprite.position,
                sprite.origin,
                sprite.size,
                sprite.pivot,
                sprite.scale,
                sprite.rotation,
                sprite.blend,
                1.0,
            );
        }
        let changed = canvas
            .pixels
            .iter()
            .zip(&before)
            .filter(|(a, b)| a != b)
            .count();
        assert!(
            changed > 50,
            "move {} frame {frame}: {changed} pixels",
            key.0
        );
        let Some(folder) = std::env::var_os("MOVE_SPRITE_PNG") else {
            continue;
        };
        let file = std::fs::File::create(
            std::path::Path::new(&folder).join(format!("move-sprite-{}.png", key.0)),
        )
        .unwrap();
        let mut encoder = png::Encoder::new(file, 512, 384);
        encoder.set_color(png::ColorType::Rgb);
        let bytes: Vec<u8> = canvas
            .pixels
            .iter()
            .flat_map(|p| [(p >> 16) as u8, (p >> 8) as u8, *p as u8])
            .collect();
        encoder
            .write_header()
            .unwrap()
            .write_image_data(&bytes)
            .unwrap();
    }
}

/// Psychic (93) stretches a copy of the target (native 11) and Brave Bird (413) fades copies (native 38).
#[test]
fn move_copies_stretch_and_fade() {
    let keys = [(93, true, 0), (413, true, 0)];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let battler = |center| crate::particle::clones::Battler {
        center,
        foot: Some(30.0),
        shadow: 0,
        flipped_offset: None,
    };
    let centers = (battler((128.0, 224.0)), battler((384.0, 120.0)));
    let draws = |key| {
        let duration = effects.duration(key).expect("script");
        (0..duration)
            .flat_map(|f| effects.clones(key, f, (0, 0), centers))
            .collect::<Vec<_>>()
    };
    let psychic = draws(keys[0]);
    assert!(
        psychic
            .iter()
            .any(|c| !c.player && c.scale.1 > 1.0 && c.blend == (28, 15))
    );
    let brave = draws(keys[1]);
    assert!(brave.iter().any(|c| c.blend != (16, 0)));
}

/// Hyper Voice (293) fills its actor-shaped window with the rippling battlefield; move 106's task 83 fills
/// its window with native window artwork.
#[test]
fn object_windows_have_a_layer_and_a_shape() {
    use crate::particle::clone_tasks::WindowLayer;
    let keys = [(293, true, 0), (106, true, 0)];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let battler = |center| crate::particle::clones::Battler {
        center,
        foot: Some(30.0),
        shadow: 0,
        flipped_offset: None,
    };
    let battlers = (battler((128.0, 224.0)), battler((384.0, 120.0)));
    let windows = |key| {
        let duration = effects.duration(key).expect("script");
        (0..duration)
            .filter_map(|f| effects.window(key, f, (0, 0), battlers))
            .collect::<Vec<_>>()
    };
    let voice = windows(keys[0]);
    assert!(voice.iter().any(
        |w| matches!(&w.layer, WindowLayer::Battlefield { rows } if rows.iter().any(|&r| r != 0))
    ));
    let artwork = windows(keys[1]);
    assert!(!artwork.is_empty() && artwork.iter().all(|w| w.artwork.is_some()));
}

/// Double Team (104) and Minimize (107) draw native 7/22's copies of the actor.
#[test]
fn ghost_tasks_draw_copies() {
    let keys = [(104, true, 0), (107, false, 0)];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let battler = |center| crate::particle::clones::Battler {
        center,
        foot: Some(30.0),
        shadow: 0,
        flipped_offset: None,
    };
    let battlers = (battler((128.0, 224.0)), battler((384.0, 120.0)));
    for (key, most) in keys.into_iter().zip([4, 3]) {
        let duration = effects.duration(key).expect("script");
        let count = (0..duration)
            .map(|f| effects.clones(key, f, (0, 0), battlers).len())
            .max();
        assert!(count >= Some(most), "move {} draws {count:?} copies", key.0);
    }
}

/// Move 231's opcode 85 lightens BG2, BG3, OBJ and the backdrop to full white and back.
#[test]
fn brightness_lightens_the_selected_planes() {
    let key = (231, true, 0);
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &[key]) else {
        return;
    };
    let duration = effects.duration(key).expect("script");
    let lit: Vec<_> = (0..duration)
        .map(|f| effects.brightness(key, f))
        .filter(|b| b.0 > 0.0)
        .collect();
    assert!(lit.iter().all(|b| b.1 == 0x3C));
    assert!(lit.iter().any(|b| b.0 == 1.0));
}

/// Extrasensory (326), Spite (180) and Nightmare (166) show a BG2 copy of a picture; Dig (91) and Nightmare
/// crop the pictures.
#[test]
fn picture_copies_and_crops_play() {
    let keys = [
        (326, true, 0),
        (180, true, 0),
        (166, true, 0),
        (91, true, 0),
        (91, true, 1),
        (151, false, 0),
    ];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let points = ((128.0, 224.0), (384.0, 100.0));
    let frames = |key| 0..effects.duration(key).expect("script");
    let copies = |key| {
        frames(key)
            .filter_map(|f| effects.picture_copy(key, f, points, (0, 0)))
            .collect::<Vec<_>>()
    };
    assert!(
        copies(keys[0])
            .iter()
            .any(|c| c.rows.as_ref().is_some_and(|r| r.iter().any(|&x| x != 0)))
    );
    assert!(copies(keys[1]).iter().any(|c| c.spite && c.blend.0 > 0));
    assert!(copies(keys[2]).iter().any(|c| c.window.is_some()));
    assert!(
        copies(keys[5])
            .iter()
            .any(|c| c.lines.is_some() && !c.player)
    );
    let crops = |key, opponent: bool| {
        frames(key).any(|f| {
            let sides = effects
                .pictures(key, f, (0, 0), (Some(22.0), Some(22.0)))
                .expect("script");
            if opponent { sides.1.crop } else { sides.0.crop }.is_some()
        })
    };
    assert!(crops(keys[2], true));
    assert!(crops(keys[3], false) || crops(keys[4], false));
}

/// Roar (46) slides the target off screen and Snatch (289, variant 1) sweeps the actor across it.
#[test]
fn slides_move_pictures_off_screen() {
    let keys = [(46, true, 0), (289, true, 1)];
    let Some(effects) = moves::Effects::read(&resources().join("HGSSMoveEffects"), &keys) else {
        return;
    };
    let farthest = |key, opponent: bool| {
        (0..effects.duration(key).expect("script"))
            .map(|f| {
                let sides = effects
                    .pictures(key, f, (0, 0), (None, None))
                    .expect("script");
                if opponent {
                    sides.1.offset.0
                } else {
                    sides.0.offset.0
                }
                .abs()
            })
            .fold(0.0, f64::max)
    };
    assert!(farthest(keys[0], true) > 200.0, "Roar");
    assert!(farthest(keys[1], false) > 200.0, "Snatch");
}
