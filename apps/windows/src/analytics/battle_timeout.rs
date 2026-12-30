//! Observe only existing animation ticks. No timer runs while waiting for a command.
use super::Event;
use crate::adventure::Page;
use crate::battle::Transition;
use crate::ui::feedback::Kind;
use std::time::{Duration, Instant};

pub fn phase(page: &Page) -> Option<&'static str> {
    Some(match page.feedback.as_ref().map(|f| &f.kind) {
        Some(Kind::Switch(Transition::Recall(_))) => "recall",
        Some(Kind::Switch(Transition::SendOut(_))) => "sendOut",
        Some(Kind::Switch(Transition::ForcedExit(_))) => "forcedExit",
        Some(Kind::Capture { .. }) => "capture",
        Some(Kind::Faint(_)) => "faint",
        Some(Kind::Stat(..)) => "statChange",
        Some(Kind::Weather(_)) => "weather",
        Some(Kind::Residual(_)) => "residual",
        Some(Kind::Confusion(..)) => "confusion",
        Some(Kind::Exit) => "battleExit",
        None if page.stage.is_some() => "defeat",
        None if page.experience.is_some() => "experience",
        None if page.motion.is_some() => "move",
        None if page.trainer.is_some() => "trainer",
        None => return None,
    })
}

#[derive(Default)]
pub struct Watch {
    step: Option<(Instant, &'static str)>,
    since: Option<Instant>,
    last_tick: Option<Instant>,
    reported: bool,
}

impl Watch {
    pub fn observe(
        &mut self,
        page: Instant,
        phase: Option<&'static str>,
        now: Instant,
    ) -> Option<Event> {
        let Some(phase) = phase else {
            self.since = None;
            return None;
        };
        if self.step != Some((page, phase)) {
            self.step = Some((page, phase));
            self.since = None;
            self.reported = false;
        }
        // A long gap in the 33 ms ticks (e.g. sleep) isn't observed animation time.
        if self
            .last_tick
            .replace(now)
            .is_some_and(|last| now.duration_since(last) > Duration::from_secs(2))
        {
            self.since = None;
        }
        if self.reported
            || now.duration_since(*self.since.get_or_insert(now)) < Duration::from_secs(30)
        {
            return None;
        }
        self.reported = true;
        Some(Event::new(
            "battle_blocked",
            vec![
                ("reason", "timeout".into()),
                ("battlePhase", phase.into()),
                ("panelVisibility", "visible".into()),
            ],
        ))
    }
}
