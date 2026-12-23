// The app maintains the start, owner and end comments around this markup. Never
// generate those comments in the editor: doing so could change the publishing Mac.
export const templates = ["classic", "compact", "trainer"] as const;
export const alignments = ["left", "center", "right"] as const;
export type Layout = {
  template: (typeof templates)[number];
  alignment: (typeof alignments)[number];
};
export const initialLayout: Layout = {
  template: "classic",
  alignment: "center",
};

export function isLayout(value: unknown): value is Layout {
  if (!value || typeof value !== "object") return false;
  const { template, alignment } = value as Partial<Layout>;
  return (
    templates.some((name) => name === template) &&
    alignments.some((name) => name === alignment)
  );
}

export function isLogin(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[a-z0-9](?:[a-z0-9]|-(?!-)){0,38}$/i.test(value) &&
    !value.endsWith("-")
  );
}

export function petWidth({ template }: Layout) {
  return { classic: 640, compact: 320, trainer: 480 }[template];
}

export function petMarkup(
  layout: Layout,
  alt: string,
  heading?: string,
  record?: string,
) {
  if (!isLayout(layout)) throw new Error("Unknown layout");
  const escape = (text: string) =>
    text
      .replaceAll("&", "&amp;")
      .replaceAll("<", "&lt;")
      .replaceAll(">", "&gt;")
      .replaceAll('"', "&quot;");
  return [
    `<div align="${layout.alignment}">`,
    ...(layout.template === "trainer" && heading
      ? [`  <strong>${escape(heading)}</strong><br />`]
      : []),
    '  <a href="https://pokeailday.com/#github-pet">',
    `    <img src="./pokeailday-pet.gif" alt="${escape(alt)}" width="${petWidth(layout)}" />`,
    "  </a>",
    ...(layout.template === "trainer" && record
      ? [`  <br /><sub>${escape(record)}</sub>`]
      : []),
    "</div>",
  ].join("\n");
}
