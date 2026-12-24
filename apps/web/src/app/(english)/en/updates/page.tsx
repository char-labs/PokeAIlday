import ReleaseNotes, { releaseMetadata } from "../../../release-notes";

export const metadata = releaseMetadata("en");

export default function Page() {
  return <ReleaseNotes locale="en" />;
}
