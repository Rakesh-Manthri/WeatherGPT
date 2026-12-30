#!/usr/bin/env python3
"""Render crisp Android adaptive icons + iOS alternate app icons from WeatherLogo.jsx SVGs.

Uses headless Google Chrome to rasterize the exact SVG geometry/gradients/blur filters
so launcher icons match the 12 adaptive weather logos on the website.
"""

import json
import subprocess
import tempfile
from pathlib import Path
from PIL import Image

REPO = Path(__file__).resolve().parent.parent
ANDROID_RES = REPO / "android/app/src/main/res"
IOS_ASSETS = REPO / "ios/Runner/Assets.xcassets"

CHROME = "/usr/bin/google-chrome"

PEARL = ("#FFFFFF", "#E2F1F9", "#B9D9E8")
GREY = ("#F3FAFF", "#BDD1E4", "#7E9CBB")
MOONLIT = ("#DFEBFF", "#99ACE4", "#5867AD")

STATES = [
    ("partly_cloudy", "WeatherIconPartlyCloudy", "Partly cloudy", "#0874D4", "#0CCDE4", PEARL),
    ("sunny", "WeatherIconSunny", "Sunny", "#1184E9", "#66E5FA", PEARL),
    ("overcast", "WeatherIconOvercast", "Overcast", "#526786", "#A9C6D9", GREY),
    ("rainy", "WeatherIconRainy", "Rainy", "#184069", "#4B9AC4", GREY),
    ("thunderstorm", "WeatherIconThunderstorm", "Thunderstorm", "#28204F", "#656DC0", ("#C5C7F3", "#8992CB", "#4A488A")),
    ("snowfall", "WeatherIconSnowfall", "Snowfall", "#5486B9", "#8AC8E4", PEARL),
    ("foggy", "WeatherIconFoggy", "Foggy", "#718B9E", "#C8D9DC", PEARL),
    ("windy", "WeatherIconWindy", "Windy", "#127995", "#63D8C6", PEARL),
    ("clear_night", "WeatherIconClearNight", "Clear night", "#101647", "#4552AE", MOONLIT),
    ("rainy_night", "WeatherIconRainyNight", "Rainy night", "#0C1839", "#205583", MOONLIT),
    ("heatwave", "WeatherIconHeatwave", "Heatwave", "#EE4D2A", "#FFBE44", PEARL),
    ("sunset", "WeatherIconSunset", "Sunset", "#8353BA", "#FF9957", ("#FFF4D6", "#FFC0AD", "#CC81A1")),
]

CLOUD = "M466 960C373 960 299 884 299 790C299 710 355 644 427 625C430 503 527 406 652 406C750 406 833 471 863 560C992 529 1110 628 1110 758C1110 872 1020 960 907 960Z"
FRONT = "M510 820C525 774 560 747 608 753C609 681 690 616 773 641C790 599 828 569 863 560L1200 450V1010H470Z"
STARS = [(188, 595), (299, 193), (594, 218), (765, 318), (997, 219), (1098, 489), (930, 436), (161, 370)]


def build_svg(state_id, sky, horizon, cloud_colors, *, mode: str) -> str:
    """mode in ('full_square', 'rounded', 'bg_only', 'fg_safe')."""
    light, mid, shade = cloud_colors
    sunny = state_id == "sunny"
    sunset = state_id == "sunset"
    hot = state_id == "heatwave"
    sun = sunny or hot or sunset or state_id == "partly_cloudy"
    night = state_id.endswith("night")
    storm = state_id == "thunderstorm"
    fog = state_id == "foggy"
    snow = state_id == "snowfall"
    rain = state_id in ("rainy", "rainy_night")
    windy = state_id == "windy"

    rad_defs = "\n".join(
        f'<radialGradient id="g-{t[1:]}"><stop stop-color="{t}"/>'
        f'<stop offset=".5" stop-color="{t}" stop-opacity=".72"/>'
        f'<stop offset="1" stop-color="{t}" stop-opacity="0"/></radialGradient>'
        for t in (light, shade, "#FFE3A9", "#75BEFF", "#FFF1AB", "#FFFFC5")
    )
    sunset_stop = '<stop offset=".54" stop-color="#F58F85"/>' if sunset else ""
    clip_shape = '<rect width="1280" height="1280" rx="300"/>' if mode == "rounded" else '<rect width="1280" height="1280"/>'

    bg_layer = f'<rect width="1280" height="1280" fill="url(#sky)"/>'
    if sunset:
        bg_layer += '<rect width="1280" height="1280" fill="#FFB476" opacity=".12"/>'

    fg_parts = []
    if night:
        for cx, cy in STARS:
            fg_parts.append(f'<circle cx="{cx}" cy="{cy}" r="7" fill="white"/>')
        fg_parts.append('<circle cx="410" cy="453" r="360" fill="url(#g-75BEFF)" opacity=".65"/>')
        fg_parts.append('<path d="M470 265A206 206 0 1 0 614 537A183 183 0 0 1 470 265" fill="#FFF3D4"/>')

    if sun:
        tx, ty = (487, 428) if sunny else (370, 620) if sunset else (426, 534)
        hr = 425 if sunny else 392
        cr = 270 if sunny else 235
        rays = ""
        if sunny:
            rays = "".join(
                f'<path transform="rotate({i * 24 - 108})" d="M0 -310v-40" stroke="#FFF6C2" stroke-width="20" stroke-linecap="round"/>'
                for i in range(10)
            )
        fg_parts.append(
            f'<g transform="translate({tx} {ty})">'
            f'<circle r="{hr}" fill="url(#g-FFF1AB)" opacity=".68"/>'
            f'<circle r="{cr}" fill="url(#sun)"/>{rays}</g>'
        )

    if hot:
        for x in (724, 807, 890):
            fg_parts.append(
                f'<path d="M{x} 348q-24 -32 0 -64t0 -62" fill="none" stroke="#FFF6DD" opacity=".75" stroke-width="15" stroke-linecap="round"/>'
            )

    if storm or state_id in ("overcast", "rainy"):
        fg_parts.append(f'<path transform="translate(-82 54) scale(.8)" d="{CLOUD}" fill="url(#cloud)" opacity=".52"/>')

    fg_parts.append(f'<path transform="translate(8 45)" d="{CLOUD}" fill="#162C55" opacity=".23" filter="url(#blur)"/>')
    fg_parts.append(
        f'<g clip-path="url(#mask)">'
        f'<path d="{CLOUD}" fill="url(#cloud)"/>'
        f'<circle cx="582" cy="547" r="245" fill="url(#g-{light[1:]})"/>'
        f'<circle cx="779" cy="667" r="227" fill="url(#g-{shade[1:]})" opacity=".36"/>'
        + ('<circle cx="454" cy="556" r="285" fill="url(#g-FFE3A9)" opacity=".65"/>' if sun else "")
        + f'<circle cx="410" cy="767" r="160" fill="url(#g-{light[1:]})" opacity=".55"/>'
        f'<path d="{FRONT}" fill="url(#rim)"/>'
        f'<path d="{CLOUD}" stroke="white" stroke-width="42" opacity=".55" filter="url(#blur)" fill="none"/>'
        f'</g>'
    )

    if snow or rain:
        for i in range(7):
            y_off = (i * 71 + 32) % 160
            d = "M0 -26V26M-23 -13L23 13M-23 13L23 -13" if snow else "M0 0l-17 41"
            sw = 10 if snow else 22
            fg_parts.append(
                f'<g transform="translate({398 + i * 95} 985)">'
                f'<path transform="translate(0 {y_off})" d="{d}" stroke="white" stroke-width="{sw}" stroke-linecap="round"/>'
                f'</g>'
            )

    if storm:
        fg_parts.append('<circle cx="681" cy="900" r="475" fill="url(#g-FFFFC5)" opacity=".2"/>')
        fg_parts.append('<path d="M638 837L521 1023H665L615 1180L820 946H712L784 837Z" fill="#FFE38F"/>')

    if fog or windy:
        for i in range(3):
            w = 760 - i * 113
            tail = "" if fog else "c78 0 62 -98 9 -77"
            sw = 68 if fog else 25
            filt = 'filter="url(#mist)"' if fog else ""
            op = 0.91 if fog else 0.95
            fg_parts.append(
                f'<path d="M{161 + i * 84} {889 + i * 87}h{w}{tail}" fill="none" stroke="white" '
                f'stroke-linecap="round" stroke-width="{sw}" {filt} opacity="{op}"/>'
            )

    fg_body = "\n".join(fg_parts)
    if mode == "bg_only":
        content = bg_layer
    elif mode == "fg_safe":
        # Center inside Android adaptive icon 66/108 safe zone (~64% scale).
        content = f'<g transform="translate(640 640) scale(0.64) translate(-640 -640)">{fg_body}</g>'
    else:
        content = bg_layer + "\n" + fg_body

    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1280 1280" width="512" height="512">
  <defs>
    <linearGradient id="sky" x2="0" y2="1">
      <stop stop-color="{sky}"/>{sunset_stop}<stop offset="1" stop-color="{horizon}"/>
    </linearGradient>
    <linearGradient id="cloud" x2=".05" y2="1.035">
      <stop stop-color="{light}"/><stop offset=".63" stop-color="{mid}"/>
      <stop offset=".90" stop-color="{shade}"/><stop offset="1" stop-color="{mid}"/>
    </linearGradient>
    <linearGradient id="rim" x2="0" y2="1">
      <stop stop-color="{light}"/><stop offset=".45" stop-color="{light}" stop-opacity=".9"/>
      <stop offset=".76" stop-color="{mid}" stop-opacity="0"/>
    </linearGradient>
    <radialGradient id="sun" fx=".36" fy=".32">
      <stop stop-color="#FFF8A2"/><stop offset=".55" stop-color="#FFE36B"/>
      <stop offset=".96" stop-color="{'#FF9B27' if hot else '#FFB542'}"/>
      <stop offset="1" stop-color="#FFDB87"/>
    </radialGradient>
    {rad_defs}
    <filter id="blur" x="-50%" y="-100%" width="200%" height="300%">
      <feGaussianBlur stdDeviation="30"/>
    </filter>
    <filter id="mist" filterUnits="userSpaceOnUse" x="0" y="660" width="1280" height="620">
      <feGaussianBlur stdDeviation="20"/>
    </filter>
    <clipPath id="mask"><path d="{CLOUD}"/></clipPath>
    <clipPath id="tile">{clip_shape}</clipPath>
  </defs>
  <g clip-path="url(#tile)">
    {content}
  </g>
</svg>"""


def render_svg_to_png(svg_text: str, out_png: Path, size: int, tmpdir: Path, transparent: bool = False):
    html_path = tmpdir / f"{out_png.stem}.html"
    bg_css = "transparent" if transparent else "#000000"
    html_path.write_text(
        f"""<!doctype html><html><head><style>
        html,body{{margin:0;padding:0;background:{bg_css};overflow:hidden;width:{size}px;height:{size}px;}}
        svg{{display:block;width:{size}px;height:{size}px;}}
        </style></head><body>{svg_text}</body></html>""",
        encoding="utf-8",
    )
    cmd = [
        CHROME,
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--hide-scrollbars",
        f"--window-size={size},{size}",
        f"--screenshot={out_png}",
    ]
    if transparent:
        cmd.append("--default-background-color=00000000")
    cmd.append(html_path.as_uri())
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    drawable_nodpi = ANDROID_RES / "drawable-nodpi"
    anydpi = ANDROID_RES / "mipmap-anydpi-v26"
    xxxhdpi = ANDROID_RES / "mipmap-xxxhdpi"
    for d in (drawable_nodpi, anydpi, xxxhdpi):
        d.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        tmpdir = Path(tmp)
        for state_id, ios_name, label, sky, horizon, cloud_colors in STATES:
            # 1) Android adaptive background (full-bleed square WebP)
            bg_png = tmpdir / f"{state_id}_bg.png"
            render_svg_to_png(
                build_svg(state_id, sky, horizon, cloud_colors, mode="bg_only"),
                bg_png,
                256,
                tmpdir,
                transparent=False,
            )
            bg_im = Image.open(bg_png).convert("RGB").resize((192, 192), Image.Resampling.LANCZOS)
            bg_im.save(drawable_nodpi / f"ic_weather_{state_id}_bg.webp", "WEBP", quality=92)

            # 2) Android adaptive foreground (safe-zone transparent WebP)
            fg_png = tmpdir / f"{state_id}_fg.png"
            render_svg_to_png(
                build_svg(state_id, sky, horizon, cloud_colors, mode="fg_safe"),
                fg_png,
                384,
                tmpdir,
                transparent=True,
            )
            fg_im = Image.open(fg_png).convert("RGBA").resize((288, 288), Image.Resampling.LANCZOS)
            fg_im.save(drawable_nodpi / f"ic_weather_{state_id}_fg.webp", "WEBP", quality=92, method=6)

            # 3) Android legacy rounded mipmap (pre-API 26)
            legacy_png = tmpdir / f"{state_id}_legacy.png"
            render_svg_to_png(
                build_svg(state_id, sky, horizon, cloud_colors, mode="rounded"),
                legacy_png,
                256,
                tmpdir,
                transparent=True,
            )
            leg_im = Image.open(legacy_png).convert("RGBA").resize((192, 192), Image.Resampling.LANCZOS)
            leg_im.save(xxxhdpi / f"ic_weather_{state_id}.webp", "WEBP", quality=90, method=6)

            # 4) Android adaptive icon XML
            (anydpi / f"ic_weather_{state_id}.xml").write_text(
                f"""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_weather_{state_id}_bg" />
    <foreground android:drawable="@drawable/ic_weather_{state_id}_fg" />
</adaptive-icon>
""",
                encoding="utf-8",
            )

            # 5) iOS alternate icon set (single-size 1024x1024 opaque RGB PNG? Use 512x512 upscaled? No, render 512->1024 or native 1024)
            # Keep repo lean by rendering 1024x1024 RGB and saving optimized PNG.
            ios_png = tmpdir / f"{state_id}_ios.png"
            render_svg_to_png(
                build_svg(state_id, sky, horizon, cloud_colors, mode="full_square"),
                ios_png,
                1024,
                tmpdir,
                transparent=False,
            )
            ios_dir = IOS_ASSETS / f"{ios_name}.appiconset"
            ios_dir.mkdir(parents=True, exist_ok=True)
            ios_im = Image.open(ios_png).convert("RGB")
            ios_im.save(ios_dir / f"{ios_name}-1024.png", "PNG", optimize=True)
            (ios_dir / "Contents.json").write_text(
                json.dumps(
                    {
                        "images": [
                            {
                                "filename": f"{ios_name}-1024.png",
                                "idiom": "universal",
                                "platform": "ios",
                                "size": "1024x1024",
                            }
                        ],
                        "info": {"author": "xcode", "version": 1},
                    },
                    indent=2,
                )
                + "\n",
                encoding="utf-8",
            )
            print(f"Generated {state_id} ({label})")

    android_bytes = sum(p.stat().st_size for p in (ANDROID_RES / "drawable-nodpi").glob("ic_weather_*")) + sum(
        p.stat().st_size for p in xxxhdpi.glob("ic_weather_*")
    )
    ios_bytes = sum(p.stat().st_size for p in IOS_ASSETS.glob("WeatherIcon*.appiconset/*.png"))
    print(f"Total Android weather icon assets: {android_bytes / 1024:.1f} KB")
    print(f"Total iOS alternate icon assets: {ios_bytes / 1024:.1f} KB")


if __name__ == "__main__":
    main()
