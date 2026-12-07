import type { Locale } from "./messages";
import updates from "./updates.json";
import feed from "../../public/releases/latest.json";

const SHOWN = 3;

// A release that updates latest.json without adding its notes here would hide the newest version.
if (updates[0]?.version !== feed.version) {
  throw new Error(
    `updates.json starts with ${updates[0]?.version}, but releases/latest.json is ${feed.version}. Add the new version's notes to updates.json.`,
  );
}

type Entry = (typeof updates)[number];

function Item({ entry, locale }: { entry: Entry; locale: Locale }) {
  return (
    <li>
      <div className="update-meta">
        <strong>v{entry.version}</strong>
        <time dateTime={entry.date}>{entry.date.replaceAll("-", ".")}</time>
      </div>
      <p>{entry.notes[locale]}</p>
    </li>
  );
}

export default function UpdateNews({
  locale,
  title,
  earlier,
}: {
  locale: Locale;
  title: string;
  earlier: string;
}) {
  const older = updates.slice(SHOWN);
  return (
    <section className="section updates" id="updates">
      <h2>{title}</h2>
      <div>
        <ol>
          {updates.slice(0, SHOWN).map((entry) => (
            <Item key={entry.version} entry={entry} locale={locale} />
          ))}
        </ol>
        <details>
          <summary>
            {earlier} ({older.length})<span className="plus" aria-hidden="true" />
          </summary>
          <ol>
            {older.map((entry) => (
              <Item key={entry.version} entry={entry} locale={locale} />
            ))}
          </ol>
        </details>
      </div>
    </section>
  );
}
