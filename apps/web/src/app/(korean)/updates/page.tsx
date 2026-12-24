import ReleaseNotes, { releaseMetadata } from "../../release-notes";

export const metadata = releaseMetadata("ko");

export default function Page() {
  return <ReleaseNotes locale="ko" />;
}
