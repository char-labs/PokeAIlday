import { renderIcon } from "../../share-image";

// Static file with a .png path so plain static hosting sends image/png.
export const dynamic = "force-static";

export function GET() {
  return renderIcon(180, { opaque: true });
}
