import type { Locale } from "./messages";
import updates, { updateDate } from "./updates";
import { homePath } from "./site-chrome";

export default function UpdateNews({
  locale,
  title,
  all,
}: {
  locale: Locale;
  title: string;
  all: string;
}) {
  return (
    <section className="section updates" id="updates">
      <h2>{title}</h2>
      <ol>
        {updates.slice(0, 3).map((entry) => (
          <li key={entry.version}>
            <div className="update-meta">
              <strong>v{entry.version}</strong>
              <time dateTime={entry.date}>{updateDate(entry)}</time>
            </div>
            <p>{entry.notes[locale]}</p>
          </li>
        ))}
      </ol>
      <a className="text-link" href={`${homePath(locale)}updates/`}>
        {all}
      </a>
    </section>
  );
}
