import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  output: "export",
  trailingSlash: true,
  // Two root layouts (Korean, English) leave no single layout for a 404, so the app ships one global page.
  experimental: {
    globalNotFound: true,
  },
};

export default nextConfig;
