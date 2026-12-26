import { useEffect, useState } from 'react';

const REPO = 'Rakesh-Manthri/WeatherGPT';
const API = `https://api.github.com/repos/${REPO}/releases?per_page=5`;

/** Live GitHub releases feed. Renders real releases the moment they are
 *  published on GitHub; until then it shows an honest empty state with
 *  build-from-source instructions instead of a fake download button. */
export default function ReleasesFeed() {
  const [state, setState] = useState({ status: 'loading', releases: [] });

  useEffect(() => {
    let alive = true;
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 8000);
    fetch(API, { headers: { Accept: 'application/vnd.github+json' }, signal: ctrl.signal })
      .then((r) => {
        if (r.status === 403 || r.status === 429) {
          // Unauthenticated GitHub API is 60 req/hr per IP — say so plainly.
          if (alive) setState({ status: 'ratelimited', releases: [] });
          return null;
        }
        return r.ok ? r.json() : Promise.reject(new Error(r.status));
      })
      .then((data) => {
        if (!alive || data === null) return;
        const releases = (Array.isArray(data) ? data : []).filter((r) => !r.draft);
        setState({ status: releases.length ? 'ready' : 'empty', releases });
      })
      .catch(() => alive && setState({ status: 'error', releases: [] }))
      .finally(() => clearTimeout(timer));
    return () => { alive = false; ctrl.abort(); clearTimeout(timer); };
  }, []);

  const fmtDate = (iso) => {
    const d = new Date(iso);
    return Number.isNaN(d.getTime())
      ? ''
      : d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' });
  };

  let body;
  if (state.status === 'loading') {
    body = <p className="rel-meta">Checking GitHub for the latest release…</p>;
  } else if (state.status === 'ready') {
    body = state.releases.map((r) => {
      const assets = r.assets ?? [];
      return (
        <div className="rel-item" key={r.id}>
          <div className="rel-tag">{r.tag_name}</div>
          <div>
            <h4>{r.name || r.tag_name || 'Untitled release'}{r.prerelease ? ' · pre-release' : ''}</h4>
            <p className="rel-meta">
              {fmtDate(r.published_at)}
              {assets.length ? ` · ${assets.map((a) => `${a.name} (${(a.size / 1048576).toFixed(0)} MB)`).join(', ')}` : ''}
            </p>
            <p>
              <a href={r.html_url} target="_blank" rel="noreferrer">Release notes &amp; downloads on GitHub →</a>
            </p>
          </div>
        </div>
      );
    });
  } else if (state.status === 'ratelimited') {
    body = (
      <div className="rel-empty">
        <h3>GitHub is rate-limiting release checks right now</h3>
        <p>The live feed will be back shortly. In the meantime, releases live here:</p>
        <p style={{ marginTop: 18 }}>
          <a className="btn btn-primary btn-sm" href={`https://github.com/${REPO}/releases`} target="_blank" rel="noreferrer">View releases on GitHub</a>
        </p>
      </div>
    );
  } else {
    // empty or error: no public release yet — say so, and give the real path in.
    body = (
      <div className="rel-empty">
        <h3>First public release is being prepared</h3>
        <p>
          WeatherGPT is under active development and has no tagged GitHub release yet — this
          section reads live from the GitHub API, so the download will appear here the moment
          v1.0.0 is published. Until then, the full source is open: clone it, run the FastAPI
          backend, and build the Flutter app yourself.
        </p>
        <p style={{ marginTop: 16 }}>
          <code>git clone https://github.com/{REPO}.git</code>
        </p>
        <p style={{ marginTop: 22, display: 'flex', gap: 12, flexWrap: 'wrap' }}>
          <a className="btn btn-primary btn-sm" href={`https://github.com/${REPO}`} target="_blank" rel="noreferrer">Star on GitHub</a>
          <a className="btn btn-ghost btn-sm" href={`https://github.com/${REPO}/releases`} target="_blank" rel="noreferrer">Watch releases</a>
        </p>
      </div>
    );
  }

  return (
    <div className="rel-box" aria-live="polite" aria-busy={state.status === 'loading'}>
      {body}
    </div>
  );
}
