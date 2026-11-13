import { renderShareImage } from "../../../share-image";

// Static file with a .png path so plain static hosting sends image/png.
export const dynamic = "force-static";

export function GET() {
  return renderShareImage("en");
}
