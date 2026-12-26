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
