import { test, expect, type Page } from '@playwright/test'
import { boot } from './fixture'

async function settings(page: Page, section: string) {
  await page.locator('[data-page="settings"]').click()
  await page.locator('nav[aria-label="设置"]').getByRole('button', { name: section, exact: true }).click()
}

function calls(page: Page) {
  return page.evaluate(() => (window as any).calls)
}

test('appearance selects the next desktop separately from light and dark mode', async ({ page }) => {
  await page.setViewportSize({ width: 800, height: 520 })
  await boot(page)
  await settings(page, '外观')
  const arc = page.getByRole('radio', { name: 'Arc UI' })
  const material = page.getByRole('radio', { name: 'Material Design 3' })
  await expect(arc).toBeChecked()
  await material.click()
  await expect.poll(() => calls(page)).toContainEqual({
    method: 'settings.set',
    args: { key: 'uiFramework', value: 'material3' },
  })
  await page.evaluate(() => (window as any).emit({ settings: { uiFramework: 'material3' } }))
  await expect(material).toBeChecked()
  await expect(page.getByText('当前使用 Arc UI')).toBeVisible()
  await expect(page.getByText(/完全退出.*Material Design 3/)).toBeVisible()
  await expect(page.getByRole('button', { name: '跟随系统', exact: true })).toHaveAttribute('aria-pressed', 'true')
  await material.press('ArrowLeft')
  await expect.poll(() => calls(page)).toContainEqual({
    method: 'settings.set',
    args: { key: 'uiFramework', value: 'arc' },
  })
})

test('settings send typed changes for tray, theme and terminal highlighting', async ({ page }) => {
  await boot(page, {
    settings: {
      runInBackground: true,
      autoCheckUpdates: false,
      themeMode: 'system',
      language: 'zh',
      syntaxHighlight: true,
      autoReconnect: false,
    },
  })
  await settings(page, '通用')
  await page.getByRole('switch', { name: '后台运行' }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'settings.set',
      args: { key: 'runInBackground', value: false },
    })
  const nav = page.locator('nav[aria-label="设置"]')
  await nav.getByRole('button', { name: '外观' }).click()
  await page.getByRole('button', { name: '深色', exact: true }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'settings.set',
      args: { key: 'themeMode', value: 'dark' },
    })
  await nav.getByRole('button', { name: 'SSH 终端' }).click()
  await page.getByLabel('变量', { exact: true }).fill('#abcdef')
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'settings.highlight',
      args: { token: 'variable', color: 0xabcdef },
    })
})

test('master password requires length and confirmation before saving', async ({ page }) => {
  await boot(page, { settings: { hasPassword: false } })
  await settings(page, '安全')
  await page.getByRole('switch', { name: '主密码', exact: true }).click()
  const dialog = page.getByRole('dialog')
  const next = dialog.getByLabel('新主密码', { exact: true })
  const confirm = dialog.getByLabel('再次输入', { exact: true })
  const save = dialog.getByRole('button', { name: '设置主密码', exact: true })
  await next.fill('short')
  await confirm.fill('short')
  await save.click()
  await expect(dialog.getByRole('alert')).toContainText('8')
  await next.fill('fixture-example')
  await save.click()
  await expect(dialog.getByRole('alert')).toContainText('不一致')
  expect(await calls(page)).not.toContainEqual(expect.objectContaining({ method: 'settings.password' }))
  await confirm.fill('fixture-example')
  await save.click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'settings.password',
      args: { action: 'set', current: '', next: 'fixture-example' },
    })
  await expect(dialog).toHaveCount(0)
})

test('locking a live workspace only allows normal unlock', async ({ page }) => {
  await boot(page, { settings: { hasPassword: true, autoLockMinutes: 15 } })
  await settings(page, '安全')
  await page.locator('.pref-content').getByRole('button', { name: '锁定', exact: true }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'settings.lock', args: {} })
  await page.evaluate((state) => (window as any).emit(state), {
    locked: true,
    settings: { canResetVault: false },
  })
  await expect(page.locator('[data-page="settings"]')).toHaveCount(0)
  await expect(page.getByRole('button', { name: '解锁', exact: true })).toBeDisabled()
  await page.getByRole('button', { name: '忘记主密码？' }).click()
  await expect(page.getByRole('alert')).toContainText('完全退出')
  await expect(page.getByRole('dialog')).toHaveCount(0)
  expect(await calls(page)).not.toContainEqual(expect.objectContaining({ method: 'settings.reset' }))
  await page.getByLabel('主密码', { exact: true }).fill('fixture-example')
  await page.getByRole('button', { name: '解锁', exact: true }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'settings.unlock',
      args: { password: 'fixture-example' },
    })
  await page.evaluate((state) => (window as any).emit(state), { locked: false })
  await expect(page.locator('[data-page="settings"]')).toBeVisible()
})

test('cold-start vault reset requires explicit confirmation', async ({ page }) => {
  await boot(page, { locked: true, settings: { hasPassword: true, canResetVault: true } })
  await page.getByRole('button', { name: '忘记主密码？' }).click()
  const dialog = page.getByRole('dialog')
  const reset = dialog.getByRole('button', { name: '重置保险库', exact: true })
  await expect(reset).toBeDisabled()
  await dialog.getByLabel('输入 RESET 以确认').fill('RESET')
  await expect(reset).toBeEnabled()
  await reset.click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'settings.reset', args: { confirm: 'RESET' } })
})

test('update approval targets only the displayed release and allows skipping', async ({ page }) => {
  await boot(page)
  await page.evaluate((state) => (window as any).emit(state), {
    settings: {
      autoCheckUpdates: false,
      update: {
        current: '0.2.2',
        latest: '0.2.3',
        target: 'supported',
      },
    },
  })
  const dialog = page.getByRole('dialog')
  await expect(dialog).toContainText('v0.2.3')
  await expect(dialog).toContainText('断开连接')
  await dialog.getByRole('button', { name: '跳过此版本' }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'settings.update',
      args: { action: 'ignore', version: '0.2.3' },
    })
  expect(await calls(page)).not.toContainEqual(
    expect.objectContaining({
      method: 'settings.update',
      args: expect.objectContaining({ action: 'install' }),
    }),
  )
})
