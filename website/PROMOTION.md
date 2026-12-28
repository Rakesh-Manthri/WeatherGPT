# WeatherGPT launch plan

**First 14 days** — Invite people to try a sample conversation and tell Rakesh what they would ask in their language. Aim for 100 visits, 10 useful questions across three languages and three reproducible GitHub issues or contributions. These are campaign targets.

## Address and launch checks

Start with **weathergpt.rakesh-manthri.cv** if you control DNS for the portfolio. A dedicated subdomain gives the project a memorable link and lets you deploy independently. If you only control the portfolio content, link to the hosted site from a project page. A free alternative for this public repository is GitHub Pages at `rakesh-manthri.github.io/WeatherGPT/` once Pages is configured.

Another [WeatherGPT project](https://github.com/steven-tey/weathergpt) already lists `weathergpt.vercel.app` as its homepage. Include “by Rakesh Manthri” in social profiles to distinguish the two projects.

For a standalone brand, check [weathergpt.com](https://lookup.icann.org/en/lookup?name=weathergpt.com) and [weathergpt.app](https://lookup.icann.org/en/lookup?name=weathergpt.app) with a registrar. Availability and prices are unconfirmed. Compare renewals, check for existing products with similar names and review [OpenAI's brand guidance](https://openai.com/brand/) before paying for a GPT-based name. Avoid implying endorsement. The .app suffix requires HTTPS.

1. Deploy the [static build](README.md#publish). Add the custom hostname at the host and follow its DNS verification instructions. For a subdomain, point only the `weathergpt` record to the host's specified target. Keep the main portfolio and mail records intact.
2. Check the certificate, mobile navigation, social preview and GitHub links. Choose one campaign URL and replace `[site]` in posts with that address. Add it to the repository About field and the portfolio. Redirect other addresses to it.
3. Verify the [release](https://github.com/Rakesh-Manthri/WeatherGPT/releases). At planning time v1.0.0 is a pre-release with source and notes. No APK is attached. The notes describe a debug-signed build with placeholder configuration. Promote the demo and source. Wait for a production-signed, configured, tested build with a unique app ID before advertising installs.
4. Record a baseline for repository stars, unique visitors and issue count. Assign Rakesh to answer comments each evening. Ask permission before quoting anyone.

## Two weeks of posts

| Day | Channel and audience | Creative and action |
| --- | --- | --- |
| 1 | LinkedIn and X, outdoor planners and developers | Post the [landscape card](public/share.jpg) with the sunset question below. Link to the demo. |
| 3 | Instagram Reels and YouTube Shorts, commuters | Publish the 20-second vertical walkthrough below. Use captions and a profile link. |
| 5 | Telugu and Hindi language communities | Ask a fluent speaker to check a localized caption. Invite natural weather questions in groups that allow project posts. |
| 7 | DEV and Flutter communities | Show how the app reads saved weather when disconnected. Include the cache timestamp and explain when fresh data is needed. Link to the setup guide and ask for a test case. |
| 10 | LinkedIn and X | Share a second clip comparing the walk in Munnar with stargazing in Ladakh. Ask which detail changed the viewer's plan. |
| 14 | GitHub and the strongest social channel | Publish a short update listing questions received, confirmed issues, fixes and the next test. Credit contributors with permission. |

## Ready-to-use copy

**LinkedIn**

> Would you drive up to a viewpoint if the sky looked cloudy? I built WeatherGPT to help answer questions like “Will I catch the sunset in Coorg?” The app pairs local forecasts with voice questions in seven languages and can reuse saved weather when you lose signal.
>
> Try a sample conversation at [site]#demo. What would you ask in your language? I’m collecting examples to improve the next build.

**X**

> A forecast says “partly cloudy.” I want to know if the sunset is worth the hike. Try WeatherGPT’s sample conversations for Coorg, Munnar and Ladakh. What would you ask next? [site]#demo

**Developer communities**

> I’m testing how a Flutter weather app should respond when a connection drops. WeatherGPT v1.0.0 improves offline startup and how chat handles local alerts. Can you reproduce a stale forecast or a misunderstood place name? Share the steps, app version and expected result without your exact address. https://github.com/Rakesh-Manthri/WeatherGPT/issues

**Vertical clip** — Keep “Sample forecast” visible throughout. At 0–3 seconds show the rain scene and ask “Walk now or wait?” At 3–10 seconds select the Munnar question and highlight the timing in the answer. At 10–16 seconds switch to the Ladakh packing question. End with the URL and “Ask it in your language” for four seconds. Include captions, use original narration and hide notifications.

## Measurement and spending

Start with organic distribution. Use separate links such as `[site]?utm_source=linkedin&utm_medium=organic_social&utm_campaign=weather_demo&utm_content=sunset#demo`. Change source and content for each post. The site has no trackers. Use host reports where available, platform outbound clicks, GitHub Traffic and a manual tally of useful replies. If the host strips query parameters, use platform counts for attribution. Record unavailable metrics as unknown.

Review on days 7 and 14. Compare outbound clicks per 1,000 impressions and useful replies per post. If clicks are low, try the walking question in the opening frame. If clicks are high but replies are scarce, ask for one specific phrase in a single language. If a channel brings at least five useful replies, consider a separately approved ₹1,500 test over three days on its strongest post. Cap at ₹500 per day and stop after day one if no useful replies arrive. Keep precise locations, recordings and personal identifiers out of the tracking sheet.
