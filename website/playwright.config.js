import { defineConfig } from '@playwright/test'

export default defineConfig({
  testDir: './tests',
  use: {
    baseURL: 'http://127.0.0.1:4174',
    launchOptions: { executablePath: process.env.CHROMIUM_PATH },
    reducedMotion: 'reduce',
  },
  webServer: {
    // Keep a dedicated test port even when a developer has another preview running.
    command: 'npm run preview -- --host 127.0.0.1 --port 4174 --strictPort --bypass-lock',
    gracefulShutdown: { signal: 'SIGTERM', timeout: 3000 },
    url: 'http://127.0.0.1:4174',
  },
})
