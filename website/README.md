# WeatherGPT Website

Project landing page for [WeatherGPT](https://github.com/Rakesh-Manthri/WeatherGPT) —
Astro static site with React islands (live GitHub releases feed, rain canvas).

## Run

```bash
cd website
npm install
npm run dev      # local dev server
npm run build    # static output in dist/
```

## Deploy

`dist/` is plain static output — deploy to Netlify, Vercel or GitHub Pages.
Planned home: `weathergpt.rakesh-manthri.cv` (subdomain of the owner's .cv domain);
update `site` in `astro.config.mjs` if the final domain changes.

## Notes

- The Releases section reads live from the GitHub API
  (`/repos/Rakesh-Manthri/WeatherGPT/releases`). Publish a release on GitHub and it
  appears here automatically; until then the section shows build-from-source steps.
- Feature tags on the page (Live / In progress) must stay honest — update them as
  roadmap phases land.
