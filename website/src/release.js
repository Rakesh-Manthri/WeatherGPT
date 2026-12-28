import { useEffect, useState } from 'react'

const repo = 'Rakesh-Manthri/WeatherGPT'
export const github = 'https://github.com/' + repo

// Snapshot for offline visits and GitHub rate limits. /latest skips pre-releases.
const snapshot = {
  tag_name: 'v1.0.0',
  published_at: '2026-12-26T18:07:07Z',
  prerelease: true,
  assets: [],
}

export function useRelease() {
  const [release, setRelease] = useState(snapshot)

  useEffect(() => {
    const controller = new AbortController()
    fetch('https://api.github.com/repos/' + repo + '/releases', { signal: controller.signal })
      .then((response) => (response.ok ? response.json() : []))
      .then((releases) => {
        if (!Array.isArray(releases)) return
        const newest = releases
          .filter((r) => r && !r.draft && r.tag_name && r.published_at)
          .sort((a, b) => Date.parse(b.published_at) - Date.parse(a.published_at))[0]
        if (newest) setRelease(newest)
      })
      .catch(() => {
        /* Keep the bundled release when GitHub is unreachable. */
      })

    return () => controller.abort()
  }, [])

  const assets = Array.isArray(release.assets) ? release.assets : []

  return {
    tag: release.tag_name,
    status: release.prerelease ? 'Pre-release' : 'Release',
    url: github + '/releases/tag/' + encodeURIComponent(release.tag_name),
    date: new Date(release.published_at).toLocaleDateString('en-US', {
      month: 'long',
      day: 'numeric',
      year: 'numeric',
      timeZone: 'UTC',
    }),
    hasApk: assets.some((asset) => typeof asset?.name === 'string' && asset.name.toLowerCase().endsWith('.apk')),
  }
}
