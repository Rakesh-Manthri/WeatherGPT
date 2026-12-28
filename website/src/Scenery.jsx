import { useEffect, useRef } from 'react'

// Keep high-frequency motion out of React's render cycle. One frame updates
// both depth planes, and the browser handles interpolation between pointer events.
function useParallax(ref) {
  useEffect(() => {
    const hero = ref.current.closest('.hero')
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)')
    let frame
    let x = 0
    let y = 0
    function paint() {
      frame = undefined
      const rect = hero.getBoundingClientRect()
      const depth = Math.max(0, Math.min(1, -rect.top / rect.height))
      hero.style.setProperty('--depth', depth)
      hero.style.setProperty('--x', x)
      hero.style.setProperty('--y', y)
      hero.classList.toggle('offscreen', rect.bottom <= 0 || document.hidden)
    }
    function schedule() {
      if (!frame && !reduced.matches) frame = requestAnimationFrame(paint)
    }
    function move(event) {
      if (event.pointerType !== 'mouse' || reduced.matches) return
      x = event.clientX / window.innerWidth - 0.5
      y = event.clientY / window.innerHeight - 0.5
      schedule()
    }
    function reset() {
      x = y = 0
      schedule()
    }
    schedule()
    hero.addEventListener('pointermove', move)
    hero.addEventListener('pointerleave', reset)
    window.addEventListener('scroll', schedule, { passive: true })
    window.addEventListener('resize', schedule)
    document.addEventListener('visibilitychange', paint)
    reduced.addEventListener('change', reset)
    return () => {
      cancelAnimationFrame(frame)
      hero.removeEventListener('pointermove', move)
      hero.removeEventListener('pointerleave', reset)
      window.removeEventListener('scroll', schedule)
      window.removeEventListener('resize', schedule)
      document.removeEventListener('visibilitychange', paint)
      reduced.removeEventListener('change', reset)
    }
  }, [ref])
}

function Atmosphere({ image }) {
  if (image === 'monsoon') return <div className="rain" />
  if (image === 'night') return <div className="meteors" />
  return (
    <div className="flock">
      {[
        [0, 45, 16],
        [34, 24, 13],
        [52, 62, 18],
        [87, 13, 10],
        [94, 51, 12],
        [122, 37, 9],
      ].map(([left, top, size], i) => (
        <svg
          key={left}
          width={size}
          viewBox="0 0 24 10"
          style={{ left, top, animationDelay: -i * 0.31 + 's', animationDuration: 1.2 + i * 0.13 + 's' }}
        >
          <path d="M0 0Q8 1 12 7Q16 1 24 0Q17 3 12 10Q7 3 0 0" />
        </svg>
      ))}
    </div>
  )
}

export default function Scenery({ scenes, index }) {
  const ref = useRef(null)
  useParallax(ref)
  return (
    <div ref={ref} className="scenery" aria-hidden="true">
      {scenes.map(({ image }, i) => (
        <div key={image} className={'scene ' + (i === index ? 'visible' : '')}>
          <img
            alt=""
            className="landscape"
            src={'./' + image + '.webp'}
            fetchPriority={i === 0 ? 'high' : 'low'}
          />
          {i === index && <Atmosphere image={image} />}
        </div>
      ))}
    </div>
  )
}
