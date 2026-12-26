import { defineConfig } from 'astro/config';
import react from '@astrojs/react';

// WeatherGPT project website — Astro static site with React islands
// (live GitHub releases feed, rain canvas). Deploys anywhere static:
// Netlify / Vercel / GitHub Pages. Set `site` once the domain is final.
export default defineConfig({
  site: 'https://weathergpt.rakesh-manthri.cv',
  integrations: [react()],
});
