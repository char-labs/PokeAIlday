// A GitHub profile README with the pet walking across it: the GIF the app publishes, acted out in CSS.
// The walk, hop and dance run on steps() so the sprite moves in whole pixels; reduced motion leaves it standing.
export default function GitHubPetPreview({
  path,
  nameplate,
  label,
}: {
  path: string;
  nameplate: string;
  label: string;
}) {
  return (
    <figure className="gh-readme" aria-label={label}>
      <figcaption className="gh-readme-bar">
        <span className="gh-readme-mark" aria-hidden="true" />
        {path}
      </figcaption>
      <div className="gh-lane" aria-hidden="true">
        <div className="gh-walker">
          <div className="gh-body">
            <img src="/sprites/025.png" width="160" height="160" alt="" />
          </div>
          <span className="gh-plate">{nameplate}</span>
        </div>
      </div>
    </figure>
  );
}
