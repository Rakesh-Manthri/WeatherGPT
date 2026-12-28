import { useState } from 'react'
import { createRoot } from 'react-dom/client'
import {
  ArrowDown,
  ArrowLeft,
  ArrowRight,
  ArrowUp,
  ArrowUpRight,
  AudioLines,
  ChevronRight,
  CloudRain,
  CloudSun,
  MapPin,
  Menu,
  MoonStar,
  Pause,
  Play,
  Plus,
  Radar,
  ShieldCheck,
  Sparkles,
  ThermometerSun,
  WifiOff,
  X,
} from 'lucide-react'
import '@fontsource-variable/dm-sans'
import '@fontsource/instrument-serif/latin-400-italic.css'
import { github, useRelease } from './release'
import Scenery from './Scenery'
import './styles.css'
import './motion.css'
import AppTour from './AppTour'

const scenes = [
  {
    place: 'Coorg, Karnataka',
    weather: 'Partly cloudy',
    temp: 24,
    Icon: CloudSun,
    image: 'sunset',
    question: 'Will I get a good view of sunset?',
    answer:
      'You have a good chance. The cloud cover over Coorg is thinning toward the west. Aim to be at the viewpoint by 5:50 pm, about 25 minutes before sunset.',
  },
  {
    place: 'Munnar, Kerala',
    weather: 'Heavy rain',
    temp: 18,
    Icon: CloudRain,
    image: 'monsoon',
    question: 'When should I go for a walk?',
    answer:
      'Wait until after 4 pm. Heavy rain in Munnar should ease into scattered showers by then. Take a rain jacket and watch out for slippery paths.',
  },
  {
    place: 'Pangong, Ladakh',
    weather: 'Clear sky',
    temp: 6,
    Icon: MoonStar,
    image: 'night',
    question: 'What should I pack for stargazing?',
    answer:
      'Bring a warm layer, gloves and a windproof jacket. Skies over Pangong look clear, but the temperature could drop from 6°C to 2°C by midnight.',
  },
]

const features = [
  [
    ThermometerSun,
    'Hyperlocal forecasts',
    'Check what it feels like outside, follow hourly changes in temperature and wind, and see the five-day outlook for your city.',
  ],
  [
    AudioLines,
    'Voice in your language',
    'Ask a question out loud and hear the answer in English, Hindi, Telugu, Tamil, Kannada, Bengali or Marathi.',
  ],
  [
    Radar,
    'Radar, Bhuvan GIS & lakes',
    'Follow the rain on radar. Explore land cover and slope on Bhuvan GIS maps of Telangana and check flood risk around nine Hyderabad lakes.',
  ],
  [
    WifiOff,
    'Offline answers',
    'Revisit saved forecasts and get on-device guidance when the signal drops. Fresh readings need a connection.',
  ],
  [
    CloudRain,
    'Historical rain baselines',
    'How unusual is today’s rain? WeatherGPT uses 45 years of ERA5 records to set rainfall alert thresholds for 10 Telangana districts.',
  ],
  [
    ShieldCheck,
    'Panchangam & verified alerts',
    'Compare rain forecasts with local Panchangam timings. WeatherGPT checks digital signatures on hazard alerts for your area.',
  ],
]

const questions = [
  [
    'Can I install WeatherGPT today?',
    <>
      Check the <a href="#releases">release section</a> for available builds. Developers can also follow the{' '}
      <a href={github + '#readme'}>setup guide</a> to run the Flutter client and FastAPI backend.
    </>,
  ],
  [
    'Does WeatherGPT work without a connection?',
    'You can look up previously saved weather and use offline safety guidance. The optional on-device language model needs to be installed first. Reconnect to refresh the forecast, radar and alerts.',
  ],
  [
    'Are the forecasts on this page live?',
    'The scenes, conversations and app tour use sample data. In the app, forecasts come from Open-Meteo or WeatherNext 3 when configured. For emergencies, follow official local warnings.',
  ],
  [
    'Where are my conversations saved?',
    'As a guest, you can search and pin chats saved on your device. Sign in to sync across devices. To leave a question out of your history, turn on incognito mode before you send it.',
  ],
  [
    'How can I contribute?',
    <>
      Try the app, share a weather question in your language, or{' '}
      <a href={github + '/issues'}>report an issue on GitHub</a>. Include the device, language and what you
      expected. Keep precise locations and credentials private.
    </>,
  ],
]

function Brand() {
  return (
    <a href="#home" className="brand" aria-label="WeatherGPT home">
      <svg width="43" height="38" viewBox="0 0 64 54" fill="none" stroke="currentColor"
        strokeWidth="3.5" strokeLinecap="round" aria-hidden="true">
        <path d="M17 30a15 15 0 0 1 30 0" />
        <path d="M5 30h6m-4-10 6 2M13 11l5 5m4-11 2 6m8-8v6m10-4-2 6m11 0-5 5m11 4-6 2m8 8h-6" />
        <path d="M3 37c23-7 35 7 58 0M9 44c18-7 29 7 46 0M15 51c12-6 22 6 34 0" />
      </svg>
      WeatherGPT
    </a>
  )
}

function GithubIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true">
      <path d="M8 0C3.58 0 0 3.58 0 8a8 8 0 0 0 5.47 7.59c.4.07.55-.17.55-.38l-.01-1.49c-2.23.49-2.7-.95-2.7-.95-.36-.92-.89-1.17-.89-1.17-.73-.5.05-.49.05-.49.81.06 1.23.83 1.23.83.72 1.23 1.88.88 2.34.67.07-.52.28-.88.51-1.08-1.78-.2-3.65-.89-3.65-3.96 0-.88.31-1.6.83-2.16-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82a7.6 7.6 0 0 1 4 0c1.53-1.03 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.52.56.83 1.28.83 2.16 0 3.08-1.88 3.75-3.66 3.95.29.25.54.74.54 1.49l-.01 2.2c0 .21.15.46.55.38A8 8 0 0 0 8 0Z" />
    </svg>
  )
}

function Header() {
  const [open, setOpen] = useState(false)
  return (
    <header
      onKeyDown={(e) => {
        if (e.key === 'Escape') setOpen(false)
      }}
    >
      <Brand />
      <button
        className="menu-button circle"
        aria-label="Toggle navigation"
        aria-controls="navigation"
        aria-expanded={open}
        onClick={() => setOpen(!open)}
      >
        {open ? <X /> : <Menu />}
      </button>
      <nav id="navigation" className={open ? 'open' : ''} onClick={() => setOpen(false)}>
        <a href="#features">Features</a>
        <a href="#demo">How it works</a>
        <a href="#app">App tour</a>
        <a href="#releases">Releases</a>
        <a href="#faq">FAQ</a>
      </nav>
      <a className="button glass github" href={github} aria-label="View on GitHub">
        <GithubIcon />
        View on GitHub <ArrowUpRight size={17} />
      </a>
    </header>
  )
}

function Conditions({ scene }) {
  return (
    <div className="conditions">
      <scene.Icon size={46} strokeWidth={1.4} />
      <span className="temp">
        {scene.temp}°<span>C</span>
      </span>
      <div>
        <strong>
          <MapPin size={15} />
          {scene.place}
        </strong>
        {scene.weather}
      </div>
    </div>
  )
}

function Hero({ release }) {
  const [index, setIndex] = useState(0)
  const [paused, setPaused] = useState(false)
  const advance = (step) => setIndex((current) => (current + step + scenes.length) % scenes.length)
  return (
    <section className={paused ? 'hero paused' : 'hero'} id="home">
      <Scenery scenes={scenes} index={index} />
      <div className="container hero-inner">
        <Header />
        <div className="hero-copy">
          <a href="#releases" className="version glass">
            <span className="dot" />
            {release.tag} <span className="bar" /> {release.status} <ChevronRight size={15} />
          </a>
          <h1>
            <span>Weather you</span>{' '}
            <span>
              can <em>talk to.</em>
            </span>
          </h1>
          <p>Ask when the rain will stop, check the radar and plan your day in one of seven languages.</p>
          <div className="actions">
            <a className="button" href="#app">
              Explore the app <ArrowDown size={19} />
            </a>
            <a className="button glass" href="#demo">
              <AudioLines size={21} /> Try the demo
            </a>
          </div>
        </div>
        <div className="scene-footer" role="group" aria-label="Sample weather scenes">
          <div className="controls">
            <button className="circle glass" aria-label="Previous scene" onClick={() => advance(-1)}>
              <ArrowLeft />
            </button>
            <button
              className="circle glass playback"
              aria-label={paused ? 'Play scenes' : 'Pause scenes'}
              onClick={() => setPaused(!paused)}
            >
              {paused ? <Play /> : <Pause />}
            </button>
            <button className="circle glass" aria-label="Next scene" onClick={() => advance(1)}>
              <ArrowRight />
            </button>
            <div className="counter" aria-hidden="true">
              <b>0{index + 1}</b>
              <span>
                <i
                  key={index}
                  className="progress"
                  style={{ '--position': ((index + 1) * 100) / scenes.length + '%' }}
                  onAnimationEnd={() => advance(1)}
                />
              </span>
              0{scenes.length}
            </div>
          </div>
          <div title="Sample forecast" aria-live={paused ? 'polite' : 'off'} aria-atomic="true">
            <Conditions key={index} scene={scenes[index]} />
          </div>
        </div>
      </div>
    </section>
  )
}

function Demo() {
  const [index, setIndex] = useState(0)
  const scene = scenes[index]
  return (
    <section id="demo" className="container section split">
      <div>
        <span className="label">How it works</span>
        <h2>
          Ask about <em>your plans.</em>
        </h2>
        <p>
          In the app, speak or type a question about a place. WeatherGPT turns local conditions into advice
          for your day. Pick a sample question to see how.
        </p>
        <div className="prompts">
          {scenes.map(({ question }, i) => (
            <button key={question} aria-pressed={index === i} onClick={() => setIndex(i)}>
              {question}
              <ArrowRight size={19} />
            </button>
          ))}
        </div>
      </div>
      <div className="forecast" aria-live="polite" aria-atomic="true">
        {scenes.map(({ image }, i) => (
          <img key={image} className={i === index ? 'visible' : ''} src={'./' + image + '.webp'} alt="" />
        ))}
        <Conditions key={scene.place} scene={scene} />
        <div className="answer" key={scene.image}>
          <strong>
            <Sparkles size={18} /> WeatherGPT
          </strong>
          <p>{scene.answer}</p>
          <small>Illustrative answer · Sample forecast</small>
        </div>
      </div>
    </section>
  )
}

function Releases({ release }) {
  return (
    <section id="releases">
      <div className="container section split">
        <div>
          <span className="label">Releases</span>
          <h2>
            Follow the <em>build.</em>
          </h2>
          <p>Explore the Flutter app and FastAPI backend. The latest source includes Bhuvan GIS maps and rainfall thresholds based on 45 years of ERA5 records.</p>
          <a className="button" href={github}>
            <GithubIcon /> View on GitHub <ArrowUpRight size={18} />
          </a>
        </div>
        <article className="release">
          <div>
            <span className="dot" />
            {release.status} · {release.date}
          </div>
          <h3>WeatherGPT {release.tag}</h3>
          {release.tag === 'v1.0.0' && (
            <p>
              This pre-release improves offline startup, connects chat to local alerts and recognizes more
              weather questions. The app tour previews interface changes made after this release.
            </p>
          )}
          <p>
            {release.hasApk
              ? 'An Android APK is attached to the release on GitHub.'
              : 'No Android APK is attached to this release. Source code is available on GitHub.'}
          </p>
          <a href={release.url}>
            View release notes <ArrowUpRight size={18} />
          </a>
          <a href={github + '/releases'}>
            All releases <ArrowUpRight size={18} />
          </a>
        </article>
      </div>
    </section>
  )
}

function App() {
  const release = useRelease()
  return (
    <>
      <main>
        <Hero release={release} />
        <section id="features" className="container section">
          <span className="label">Features</span>
          <h2>
            Beyond the <em>forecast.</em>
          </h2>
          <div className="features">
            {features.map(([Icon, title, text]) => (
              <article key={title}>
                <Icon size={32} strokeWidth={1.5} />
                <h3>{title}</h3>
                <p>{text}</p>
              </article>
            ))}
          </div>
        </section>
        <Demo />
        <AppTour />
        <Releases release={release} />
        <section id="faq" className="container section split">
          <div>
            <span className="label">FAQ</span>
            <h2>
              Good to <em>know.</em>
            </h2>
          </div>
          <div>
            {questions.map(([question, answer]) => (
              <details key={question}>
                <summary>
                  {question}
                  <Plus size={20} />
                </summary>
                <p>{answer}</p>
              </details>
            ))}
          </div>
        </section>
      </main>
      <footer className="container">
        <Brand />
        <span>
          Built by <a href="https://github.com/Rakesh-Manthri">Rakesh Manthri</a>
        </span>
        <a href="#home">
          Back to top <ArrowUp size={16} />
        </a>
      </footer>
    </>
  )
}

createRoot(document.getElementById('root')).render(<App />)
