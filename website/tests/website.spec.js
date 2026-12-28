import { test, expect } from '@playwright/test'

const api = 'https://api.github.com/repos/Rakesh-Manthri/WeatherGPT/releases'

test('uses the bundled pre-release if GitHub is rate-limited', async ({ page }) => {
  await page.route(api, (route) => route.fulfill({ status: 403 }))
  await page.goto('/')
  await page.locator('.version').click()
  await expect(page.locator('#releases')).toBeInViewport()
  await expect(page.locator('.release')).toContainText('No Android APK')
  await expect(page.getByText('View release notes')).toHaveAttribute('href', /releases\/tag\/v1\.0\.0$/)
})

test('updates the badge, build availability and notes for a new release', async ({ page }) => {
  await page.route(api, (route) =>
    route.fulfill({
      json: [
        { tag_name: 'v1.1', published_at: '2027-01-01T00:00:00Z', assets: [] },
        { tag_name: 'v1.2', published_at: '2027-02-01T00:00:00Z', assets: [{ name: 'test.apk' }] },
        { tag_name: 'draft', published_at: '2027-03-01T00:00:00Z', draft: true },
      ],
    }),
  )
  await page.goto('/')
  await expect(page.locator('.version')).toContainText('v1.2')
  await expect(page.locator('.release')).toContainText('An Android APK is attached')
  await expect(page.getByText('View release notes')).toHaveAttribute('href', /releases\/tag\/v1\.2$/)
})

test('handles malformed GitHub release payloads safely', async ({ page }) => {
  await page.route(api, (route) =>
    route.fulfill({
      json: [{ tag_name: 'v1.3', published_at: '2027-03-01T00:00:00Z', assets: null }],
    }),
  )
  await page.goto('/')
  await expect(page.locator('.version')).toContainText('v1.3')
  await expect(page.locator('.release')).toContainText('No Android APK')
})

test('displays Bhuvan GIS, ERA5 baselines and app screenshots', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await page.goto('/')
  await expect(page.locator('#features')).toContainText('Bhuvan GIS')
  await expect(page.locator('#features')).toContainText('ERA5')
  const imgs = page.locator('#app img')
  await expect(imgs).toHaveCount(2)
  for (let i = 0; i < 2; i++) {
    await imgs.nth(i).scrollIntoViewIfNeeded()
    await expect.poll(() => imgs.nth(i).evaluate((el) => el.complete && el.naturalWidth > 0)).toBe(true)
  }
})

for (const width of [320, 390, 768, 1280, 1440]) {
  test('explore weather, questions and navigation at ' + width + 'px', async ({ page }) => {
    await page.setViewportSize({ width, height: 800 })
    await page.route(api, (route) => route.abort())
    await page.goto('/')
    await page.evaluate(() => document.fonts.ready)
    await page.getByLabel('Previous scene').click()
    await expect(page.locator('.scene-footer')).toContainText('Pangong')
    await page.getByLabel('Next scene').click()
    await expect(page.locator('.scene-footer')).toContainText('Coorg')
    if (width < 851) await page.getByLabel('Toggle navigation').click()
    await page.getByRole('link', { name: 'How it works' }).click()
    await expect(page.locator('#demo')).toBeInViewport()
    await page.getByText('When should I go for a walk?').click()
    await expect(page.locator('.answer')).toContainText('Heavy rain in Munnar')
    await page.getByText('Are the forecasts on this page live?').click()
    await expect(page.locator('details[open] p')).toContainText('sample data')
    expect(await page.evaluate(() => document.body.scrollWidth)).toBe(width)
    await page.getByText('Back to top').click()
    await expect(page.locator('header')).toBeInViewport()
  })
}

test('reduced motion keeps manual scene navigation without autoplay', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await page.goto('/')
  await expect(page.getByLabel('Pause scenes')).toBeHidden()
  await expect(page.locator('.progress')).toHaveCSS('animation-name', 'none')
  await page.getByLabel('Next scene').click()
  await expect(page.locator('.scene-footer')).toContainText('Munnar')
  await expect(page.locator('.scenery')).toHaveCSS('translate', 'none')
})

for (const width of [390, 1280]) {
  test('parallax, pause and automatic scene change at ' + width + 'px', async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await page.setViewportSize({ width, height: 800 })
    await page.route(api, (route) => route.abort())
    await page.goto('/')
    await page.getByLabel('Pause scenes').click()
    await expect(page.locator('.progress')).toHaveCSS('animation-play-state', 'paused')
    await expect(page.locator('.flock')).toHaveCSS('animation-play-state', 'paused')
    await page.getByLabel('Play scenes').click()
    await expect(page.locator('.progress')).toHaveCSS('animation-play-state', 'running')
    // Advance the actual CSS clock without waiting twelve seconds.
    await page.locator('.progress').evaluate((el) => el.getAnimations()[0].finish())
    await expect(page.locator('.scene-footer')).toContainText('Munnar')
    await page.evaluate(() => window.scrollTo({ top: 320, behavior: 'instant' }))
    await expect(page.locator('.scenery')).not.toHaveCSS('translate', '0px')
    await expect
      .poll(() => page.locator('.scenery').evaluate((el) => el.getBoundingClientRect().top))
      .toBeGreaterThan(-250)
    await page.evaluate(() => window.scrollTo({ top: 900, behavior: 'instant' }))
    await expect(page.locator('.progress')).toHaveCSS('animation-play-state', 'paused')
    await expect(page.locator('.features article').first()).toHaveCSS('opacity', '1')
  })
}
