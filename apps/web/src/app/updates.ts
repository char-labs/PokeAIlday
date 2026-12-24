import type { Locale } from "./messages";
import updates from "./updates.json";
import feed from "../../public/releases/latest.json";

// A release that updates latest.json without adding its notes here would hide the newest version.
if (updates[0]?.version !== feed.version) {
  throw new Error(
    `updates.json starts with ${updates[0]?.version}, but releases/latest.json is ${feed.version}. Add the new version's notes to updates.json.`,
  );
}

export type Update = (typeof updates)[number];
export default updates;

export const updateDate = (update: Update) => update.date.replaceAll("-", ".");

// Fourteen early notes end with the same install advice; the release page says it once.
const advice = /^(업데이트가 안 되면 PokeAIlday를|If updating fails, move PokeAIlday)/;

/** One change per sentence. "Lt." and "Exp." do not end one. */
export function changes(update: Update, locale: Locale): string[] {
  return update.notes[locale]
    .split(/(?<=[.!?])(?<!\b(?:Lt|Exp)\.)\s+/)
    .filter((sentence) => !advice.test(sentence));
}
