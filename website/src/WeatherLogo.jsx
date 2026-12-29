import { useId, useRef, useState } from 'react'
import { X } from 'lucide-react'
import './logo.css'

// All variants share the tile, two cloud contours and light positions.
// Only the sky, light source, shading and weather layers change.
const pearl = ['#FFFFFF', '#E2F1F9', '#B9D9E8']
const grey = ['#F3FAFF', '#BDD1E4', '#7E9CBB']
const moonlit = ['#DFEBFF', '#99ACE4', '#5867AD']
const palettes = {
  'Partly cloudy': ['#0874D4', '#0CCDE4', pearl],
  Sunny: ['#1184E9', '#66E5FA', pearl],
  Overcast: ['#526786', '#A9C6D9', grey],
  Rainy: ['#184069', '#4B9AC4', grey],
  Thunderstorm: ['#28204F', '#656DC0', ['#C5C7F3', '#8992CB', '#4A488A']],
  Snowfall: ['#5486B9', '#8AC8E4', pearl],
  Foggy: ['#718B9E', '#C8D9DC', pearl],
  Windy: ['#127995', '#63D8C6', pearl],
  'Clear night': ['#101647', '#4552AE', moonlit],
  'Rainy night': ['#0C1839', '#205583', moonlit],
  Heatwave: ['#EE4D2A', '#FFBE44', pearl],
  Sunset: ['#8353BA', '#FF9957', ['#FFF4D6', '#FFC0AD', '#CC81A1']],
}
const cloud = 'M466 960C373 960 299 884 299 790C299 710 355 644 427 625C430 503 527 406 652 406C750 406 833 471 863 560C992 529 1110 628 1110 758C1110 872 1020 960 907 960Z'
const front = 'M510 820C525 774 560 747 608 753C609 681 690 616 773 641C790 599 828 569 863 560L1200 450V1010H470Z'
const stars = [[188,595],[299,193],[594,218],[765,318],[997,219],[1098,489],[930,436],[161,370]]

function Precipitation({ snow }) {
  return Array.from({ length: 7 }, (_, i) => (
    <g key={i} transform={`translate(${398 + i * 95} 985)`}>
      <path className={snow ? 'snowflake' : 'drop'} style={{ animationDelay: -i * (snow ? 1.95 : .975) + 's' }}
        d={snow ? 'M0 -26V26M-23 -13L23 13M-23 13L23 -13' : 'M0 0l-17 41'}
        transform={`translate(0 ${(i * 71 + 32) % 160})`}
        stroke="white" strokeWidth={snow ? 10 : 22} strokeLinecap="round" />
    </g>
  ))
}

export function WeatherLogo({ condition = 'Partly cloudy', size = 40, animate = false }) {
  const id = useId()
  const paint = (key) => `url(#${id}-${key})`
  const [sky, horizon, [light, mid, shade]] = palettes[condition]
  const sunny = condition === 'Sunny'
  const sunset = condition === 'Sunset'
  const hot = condition === 'Heatwave'
  const sun = sunny || hot || sunset || condition === 'Partly cloudy'
  const night = condition.endsWith('night')
  const storm = condition === 'Thunderstorm'
  const fog = condition === 'Foggy'
  const snow = condition === 'Snowfall'

  return (
    <svg viewBox="0 0 1280 1280" width={size} height={size} aria-hidden="true"
      className={animate ? 'weather-logo moving' : 'weather-logo'} data-condition={condition}>
      <defs>
        <linearGradient id={id + '-sky'} x2="0" y2="1">
          <stop stopColor={sky} />
          {sunset && <stop offset=".54" stopColor="#F58F85" />}
          <stop offset="1" stopColor={horizon} />
        </linearGradient>
        <linearGradient id={id + '-cloud'} x2=".05" y2="1.035">
          <stop stopColor={light} /><stop offset=".63" stopColor={mid} />
          <stop offset=".90" stopColor={shade} /><stop offset="1" stopColor={mid} />
        </linearGradient>
        <linearGradient id={id + '-rim'} x2="0" y2="1">
          <stop stopColor={light} /><stop offset=".45" stopColor={light} stopOpacity=".9" />
          <stop offset=".76" stopColor={mid} stopOpacity="0" />
        </linearGradient>
        <radialGradient id={id + '-sun'} fx=".36" fy=".32">
          <stop stopColor="#FFF8A2" /><stop offset=".55" stopColor="#FFE36B" />
          <stop offset=".96" stopColor={hot ? '#FF9B27' : '#FFB542'} />
          <stop offset="1" stopColor="#FFDB87" />
        </radialGradient>
        {[light, shade, '#FFE3A9', '#75BEFF', '#FFF1AB', '#FFFFC5'].map(tint =>
          <radialGradient key={tint} id={id + '-' + tint.slice(1)}>
            <stop stopColor={tint} /><stop offset=".5" stopColor={tint} stopOpacity=".72" />
            <stop offset="1" stopColor={tint} stopOpacity="0" />
          </radialGradient>)}
        <filter id={id + '-blur'} x="-50%" y="-100%" width="200%" height="300%">
          <feGaussianBlur stdDeviation="30" />
        </filter>
        <filter id={id + '-mist'} filterUnits="userSpaceOnUse" x="0" y="660" width="1280" height="620">
          <feGaussianBlur stdDeviation="20" />
        </filter>
        <clipPath id={id + '-mask'}><path d={cloud} /></clipPath>
        <clipPath id={id + '-tile'}><rect width="1280" height="1280" rx="300" /></clipPath>
      </defs>
      <g clipPath={paint('tile')}>
        <rect width="1280" height="1280" fill={paint('sky')} />
        {sunset && <rect className="dusk" width="1280" height="1280" fill="#FFB476" opacity=".12" />}
        {night && <>
          {stars.map(([cx, cy], i) => <circle key={i} className="star" style={{ animationDelay: -i * .7 + 's' }} cx={cx} cy={cy} r="7" fill="white" />)}
          <circle cx="410" cy="453" r="360" fill={paint('75BEFF')} opacity=".65" />
          <path d="M470 265A206 206 0 1 0 614 537A183 183 0 0 1 470 265" fill="#FFF3D4" />
        </>}
        {sun && <g transform={sunny ? 'translate(487 428)' : sunset ? 'translate(370 620)' : 'translate(426 534)'}>
          <circle className="halo" r={sunny ? 425 : 392} fill={paint('FFF1AB')} opacity=".68" />
          <circle r={sunny ? 270 : 235} fill={paint('sun')} />
          {sunny && Array.from({ length: 10 }, (_, i) =>
            <path key={i} transform={`rotate(${i * 24 - 108})`} d="M0 -310v-40" stroke="#FFF6C2" strokeWidth="20" strokeLinecap="round" />)}
        </g>}
        {hot && [724,807,890].map((x, i) => <path key={x} className="heat" style={{ animationDelay: -i + 's' }}
          d={`M${x} 348q-24 -32 0 -64t0 -62`} fill="none" stroke="#FFF6DD" opacity=".75" strokeWidth="15" strokeLinecap="round" />)}
        {(storm || condition === 'Overcast' || condition === 'Rainy') &&
          <path transform="translate(-82 54) scale(.8)" d={cloud} fill={paint('cloud')} opacity=".52" />}
        <g className={['Overcast', 'Partly cloudy'].includes(condition) ? 'floating' : undefined}>
          <path transform="translate(8 45)" d={cloud} fill="#162C55" opacity=".23" filter={paint('blur')} />
          <g clipPath={paint('mask')}>
            <path d={cloud} fill={paint('cloud')} />
            <circle cx="582" cy="547" r="245" fill={paint(light.slice(1))} />
            <circle cx="779" cy="667" r="227" fill={paint(shade.slice(1))} opacity=".36" />
            {sun && <circle cx="454" cy="556" r="285" fill={paint('FFE3A9')} opacity=".65" />}
            <circle cx="410" cy="767" r="160" fill={paint(light.slice(1))} opacity=".55" />
            <path d={front} fill={paint('rim')} />
            <path d={cloud} stroke="white" strokeWidth="42" opacity=".55" filter={paint('blur')} fill="none" />
          </g>
        </g>
        {(snow || condition.startsWith('Rainy')) && <Precipitation snow={snow} />}
        {storm && <>
          <circle className="flash" cx="681" cy="900" r="475" fill={paint('FFFFC5')} opacity=".2" />
          <path d="M638 837L521 1023H665L615 1180L820 946H712L784 837Z" fill="#FFE38F" />
        </>}
        {(fog || condition === 'Windy') && [0,1,2].map(i =>
          <path key={i} className="breeze" style={{ animationDelay: -i * 1.6 + 's' }}
            d={`M${161 + i * 84} ${889 + i * 87}h${760 - i * 113}${fog ? '' : 'c78 0 62 -98 9 -77'}`}
            fill="none" stroke="white" strokeLinecap="round" strokeWidth={fog ? 68 : 25}
            filter={fog ? paint('mist') : undefined} opacity={fog ? .91 : .95} />)}
      </g>
    </svg>
  )
}

export function LogoGallery() {
  const dialog = useRef(null)
  const [paused, setPaused] = useState(false)
  const [selected, select] = useState('Partly cloudy')
  const [sky, horizon, [light, , shade]] = palettes[selected]
  return (
    <>
      <button className="logo-link" aria-haspopup="dialog" onClick={() => dialog.current.showModal()}>Explore logos</button>
      <dialog className="logo-gallery" ref={dialog} aria-labelledby="logo-title">
        <div className="logo-heading">
          <h2 id="logo-title">WeatherGPT <em>logos</em></h2>
          <button className="circle" onClick={() => dialog.current.close()} aria-label="Close logos"><X /></button>
        </div>
        <div className="logo-content">
          <div className="logo-preview">
            <WeatherLogo condition={selected} size={196} animate={!paused} />
            <div aria-live="polite">
              <h3>{selected}</h3>
              <div className="swatches">
                {[sky, horizon, light, shade].map(color => <span key={color}><i style={{ background: color }} />{color}</span>)}
              </div>
              <button className="logo-pause" onClick={() => setPaused(!paused)}>
                {paused ? 'Play animation' : 'Pause animation'}
              </button>
            </div>
          </div>
          <div className="logo-options">
            {Object.keys(palettes).map(condition => (
              <button key={condition} aria-pressed={selected === condition} onClick={() => select(condition)}>
                <WeatherLogo condition={condition} size={66} />
                {condition}
              </button>
            ))}
          </div>
        </div>
      </dialog>
    </>
  )
}
