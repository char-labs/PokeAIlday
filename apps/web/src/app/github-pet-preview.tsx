// A GitHub profile README holding the GIF the app itself draws (ProfilePetGIF, Pikachu Lv.12), so the page moves exactly
// as a README does. If the app's animation changes, export these pictures again. Reduced motion gets the first frame.
export default function GitHubPetPreview({
  locale,
  path,
  label,
}: {
  locale: "ko" | "en";
  path: string;
  label: string;
}) {
  return (
    <figure className="gh-readme">
      <figcaption className="gh-readme-bar">
        <span className="gh-readme-mark" aria-hidden="true" />
        {path}
      </figcaption>
      <picture>
        <source media="(prefers-reduced-motion: reduce)" srcSet={`/sprites/github-pet-${locale}-still.png`} />
        <img className="gh-pet" src={`/sprites/github-pet-${locale}.gif`} width="640" height="164" loading="lazy" alt={label} />
      </picture>
    </figure>
  );
}
