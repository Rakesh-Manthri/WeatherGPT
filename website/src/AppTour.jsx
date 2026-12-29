import { useRef, useState } from 'react'
import {
  ArrowLeft, ArrowRight, Expand, History, MessageCircle, Newspaper,
  Search, Settings, Sun, X,
} from 'lucide-react'
import './tour.css'

const screens = [
  {
    id: 'home', label: 'Ask', Icon: Search, scene: 'sunset',
    title: 'Start with a question',
    text: 'Type or speak in your language. Check the map or news from the top bar and come back to your draft.',
    alt: 'WeatherGPT home with a Search and Map switch, a language picker and suggested questions',
  },
  {
    id: 'chat', label: 'Chat', Icon: MessageCircle, scene: 'monsoon',
    title: 'Do I need an umbrella?',
    text: 'See when showers are likely in Hyderabad, ask a follow-up or open the radar to track the rain.',
    alt: 'A conversation about rain in Hyderabad with an hourly forecast and a recommendation to take an umbrella',
  },
  {
    id: 'weather', label: 'Weather', Icon: Sun, scene: 'night',
    title: 'Find a window to go outside',
    text: 'Compare today’s temperature and air quality with the hourly outlook. Expand the five-day forecast to plan further ahead.',
    alt: 'Hyderabad weather dashboard with temperatures, air quality and an hourly chart',
  },
  {
    id: 'history', label: 'History', Icon: History, scene: 'sunset',
    title: 'Pick up where you left off',
    text: 'Search past questions and pin the chats you check most. Use incognito mode to keep a question out of your history.',
    alt: 'Chat history with a search field, a pinned question and recent conversations',
  },
  {
    id: 'news', label: 'News', Icon: Newspaper, scene: 'monsoon',
    title: 'Check the source',
    text: 'Filter bulletins by topic, from cyclones to sowing conditions. Open the original story from its publisher or revisit saved reports offline.',
    alt: 'Saved weather and agriculture bulletins with publication times and links to the original reports',
  },
  {
    id: 'settings', label: 'Offline', Icon: Settings, scene: 'night',
    title: 'Plan for patchy reception',
    text: 'Save a forecast before you head out. On supported devices, download the optional AI model for offline questions.',
    alt: 'Settings showing offline mode, device compatibility, model download and saved weather controls',
  },
]

export default function AppTour() {
  const [index, setIndex] = useState(0)
  const dialog = useRef(null)
  const start = useRef(null)
  const screen = screens[index]
  const advance = (step) => setIndex((i) => (i + step + screens.length) % screens.length)

  function handleKey(event) {
    if (!['ArrowRight', 'ArrowLeft'].includes(event.key) || event.altKey || event.metaKey) return
    event.preventDefault()
    const step = event.key === 'ArrowRight' ? 1 : -1
    const choices = event.target.closest('.tour-choices')
    if (choices) {
      const buttons = [...choices.querySelectorAll('button')]
      const next = (buttons.indexOf(event.target) + step + screens.length) % screens.length
      buttons[next].focus()
      setIndex(next)
    } else {
      advance(step)
    }
  }

  const swipe = {
    onTouchStart(event) {
      start.current = event.touches.length === 1 ? event.touches[0] : null
    },
    onTouchEnd(event) {
      if (!start.current || event.touches.length) return
      const end = event.changedTouches[0]
      const dx = end.clientX - start.current.clientX
      const dy = end.clientY - start.current.clientY
      if (Math.abs(dx) > Math.max(45, Math.abs(dy) * 1.5)) advance(dx < 0 ? 1 : -1)
      start.current = null
    },
  }

  const controls = (
    <div className="tour-controls">
      <button className="circle" aria-label="Previous app screen" onClick={() => advance(-1)}>
        <ArrowLeft />
      </button>
      <span aria-hidden="true">0{index + 1} <i /> 0{screens.length}</span>
      <button className="circle" aria-label="Next app screen" onClick={() => advance(1)}>
        <ArrowRight />
      </button>
    </div>
  )

  return (
    <section id="app" aria-labelledby="tour-heading" onKeyDown={handleKey}>
      <div className="container section tour">
        <div className="tour-copy">
          <span className="label">App tour</span>
          <h2 id="tour-heading">Inside the <em>app.</em></h2>
          <div className="tour-choices" role="group" aria-label="Choose an app screen">
            {screens.map(({ id, Icon, label }, i) => (
              <button key={id} aria-pressed={index === i} onClick={() => setIndex(i)}>
                <Icon size={19} strokeWidth={1.7} /> {label}
              </button>
            ))}
          </div>
          <div aria-live="polite" aria-atomic="true" className="tour-description">
            <div key={screen.id}>
              <h3>{screen.title}</h3>
              <p>{screen.text}</p>
            </div>
          </div>
          {controls}
        </div>
        <figure className="tour-stage" {...swipe}>
          <img key={screen.scene} className="tour-backdrop" src={'./' + screen.scene + '.webp'} alt="" loading="lazy" />
          <button className="tour-zoom" aria-label={'Enlarge ' + screen.label + ' screenshot'}
            aria-haspopup="dialog" onClick={() => dialog.current.showModal()}>
            <img key={screen.id} className="phone" src={'./app-' + screen.id + '.png'}
              width="824" height="1784" alt={screen.alt} loading="lazy" />
            <span className="circle glass"><Expand /></span>
          </button>
          <figcaption>Flutter app preview · Sample data</figcaption>
        </figure>
      </div>
      <dialog ref={dialog} className="tour-viewer" aria-label="App screenshots"
        onClick={(event) => { if (event.target === dialog.current) dialog.current.close() }}>
        <button className="circle glass close-tour" aria-label="Close screenshot" onClick={() => dialog.current.close()}>
          <X />
        </button>
        <div className="viewer-content" {...swipe}>
          <img src={'./app-' + screen.id + '.png'} alt={screen.alt} loading="lazy" />
          <strong aria-live="polite">{screen.label} · {index + 1} of {screens.length}</strong>
          {controls}
        </div>
      </dialog>
    </section>
  )
}
