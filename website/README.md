# WeatherGPT website

The React and Vite landing page runs independently of Flutter and FastAPI. From this directory, use Node 22.12+ (tested with Node 24) and npm.

```sh
npm ci
npm run dev
```

## Verify

```sh
npx playwright install chromium
npm test
```

If Chromium is already available, skip the browser download and run `CHROMIUM_PATH=/usr/bin/chromium npm test` with its executable path. The suite builds the site, serves the result on port 4174 and tests responsive navigation, sample conversations and release states. Tests stub GitHub requests.

## Publish

Use `website` as the hosting project's root, `npm ci && npm run build` as the build command and `dist` as the static output. Use `npm run preview` to inspect a production build locally. Paths are relative so the same output works at a domain root or a project path ending in a slash. No API keys or backend deployment are required. Never publish the repository root or the app's environment files.

- The browser requests [public GitHub releases](https://api.github.com/repos/Rakesh-Manthri/WeatherGPT/releases), including pre-releases. If the API is unavailable, it keeps the snapshot in `src/release.js`. Refresh the snapshot and version-specific copy in `src/main.jsx` when shipping a new version. No credentials are sent by the site.
- The weather scenes and answers are illustrative. They use generated landscape artwork and fixed examples. The demo never requests a microphone or location.
- The social preview references `public/share.jpg` on GitHub's master branch. It becomes available there after merge. Once you choose a permanent URL, point the Open Graph image at that host and set a matching canonical URL.
- See [the launch plan](PROMOTION.md) for domain options, suggested posts and rollout checks.

## App tour

The homepage links to `#app`. Visitors can choose a screen, swipe across the preview, open an enlarged screenshot or use the arrow keys. Escape closes the viewer. The six screenshots show sample data and may preview changes made after the GitHub release.

The site builds independently from its own directory. When refreshing screenshots, copy the corresponding Flutter captures from `docs/screenshots` in the repository root to `website/public/app-<name>.png`. Keep the screen labels and descriptions in `src/AppTour.jsx` in sync.

## Weather logos

The header logo follows the sample forecast in the hero. Use **Explore logos** in the footer to view all twelve conditions, inspect a palette or pause the selected animation. The gallery and header respect reduced motion. This feature runs entirely on the website and requests no location data.

`src/WeatherLogo.jsx` defines the palettes, shared cloud contours and weather layers. `src/logo.css` controls the motion. The favicon uses the partly cloudy variant. The Android launcher stays unchanged.

![Twelve WeatherGPT logo variants](../docs/screenshots/weather-logos.png)
