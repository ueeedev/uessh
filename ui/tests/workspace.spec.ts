import { test, expect, type Page } from '@playwright/test'
import { boot } from './fixture'

const sessions = {
  home: false,
  active: 'one',
  tab: 'a',
  tabs: [
    {
      id: 'a',
      focused: 'one',
      number: 1,
      panes: ['one', 'two'],
      broadcast: false,
      layout: { axis: 'row', children: [{ id: 'one' }, { id: 'two' }], weights: [0.5, 0.5] },
    },
  ],
  items: {
    one: { id: 'one', label: 'Atlas', target: 'example.test', status: 'connected' },
    two: { id: 'two', label: 'Local', local: true, target: 'local', status: 'connected' },
  },
}
const calls = (page: Page) => page.evaluate(() => (window as any).calls)
test('file panel reconnects and the download notice lasts through a slow transfer', async ({ page }) => {
  await boot(page, { sessions })
  await page.evaluate(() => {
    const w = window as any
    const send = w.uesshCall
    w.uesshCall = (method: string, args: any) => {
      if (method === 'files.list')
        return Promise.resolve([{ name: 'result.txt', path: '/result.txt', dir: false, ext: 'txt', size: 4 }])
      if (method === 'files.download') return new Promise((resolve) => (w.finishDownload = resolve))
      return send(method, args)
    }
    w.emit({
      files: { id: 'one', connected: true, path: '/', sort: 'name', ascending: true },
      settings: { showFilePanel: true },
    })
  })
  await page.locator('.fs-item').getByText('result.txt').click({ button: 'right' })
  await page.getByRole('menuitem', { name: '下载…' }).click()
  await expect(page.locator('.fs-feedback')).toContainText('正在下载')
  await page.waitForTimeout(3200)
  await expect(page.locator('.fs-feedback')).toContainText('正在下载')
  await page.evaluate(() => (window as any).finishDownload(true))
  await expect(page.locator('.fs-feedback')).toContainText('下载完成')
  await page.evaluate((items) => {
    ;(window as any).emit({ sessions: { items: { ...items, one: { ...items.one, connectedAt: 42 } } } })
  }, sessions.items)
  await expect
    .poll(async () => (await calls(page)).filter((c: any) => c.method === 'files.start').length)
    .toBe(2)
})

test('offline Windows chrome, theme and minimum desktop bounds', async ({ page }) => {
  const remote: string[] = []
  page.on('request', (r) => {
    if (/^https?:/.test(r.url())) remote.push(r.url())
  })
  await page.setViewportSize({ width: 800, height: 520 })
  await boot(page, { platform: 'windows', locale: 'en', theme: 'dark' })
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark')
  await page.locator('[data-page="local"]').click()
  await page.getByRole('button', { name: 'Maximize or restore' }).click()
  await expect
    .poll(() => calls(page))
    .toEqual(
      expect.arrayContaining([
        { method: 'sessions.local', args: {} },
        { method: 'window.maximize', args: {} },
      ]),
    )
  await page.evaluate(() => (window as any).emit({ theme: 'light' }))
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'light')
  expect(remote).toEqual([])
})

test('visible horizontal panes, output routing, input, resize and split shortcut', async ({ page }) => {
  await boot(page, { sessions, platform: 'windows' })
  await expect(page.locator('.xterm-screen')).toHaveCount(2)
  for (const pane of await page.locator('.xterm-screen').all()) {
    expect((await pane.boundingBox())?.height).toBeGreaterThan(300)
  }
  await page.evaluate(() =>
    (window as any).uesshReceive({
      type: 'output',
      chunks: { one: 'hello\\r\\n', two: 'second' },
      spans: { two: [[0, 0, 6, '#22aa33']] },
    }),
  )
  await expect(page.locator('[data-session="two"] .xterm-rows')).toContainText('second')
  await expect(page.locator('[data-session="one"] .xterm-rows')).not.toContainText('second')
  await page.locator('[data-session="one"] .xterm-helper-textarea').focus()
  await page.keyboard.press('a')
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'sessions.input', args: { id: 'one', text: 'a' } })
  await page.keyboard.press('Control+Shift+d')
  await page.getByRole('dialog').getByText('本地终端').click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'sessions.open', args: { hostId: 'uessh-local', id: 'one', side: 'right' } })
  await page.setViewportSize({ width: 800, height: 520 })
  await expect
    .poll(
      async () =>
        (await calls(page)).filter((c: any) => c.method === 'sessions.size' && c.args.cols < 55).length,
    )
    .toBeGreaterThanOrEqual(2)
})

test('device reports are not sent as broadcast keystrokes', async ({ page }) => {
  await boot(page, { sessions })
  const input = page.locator('[data-session="one"] .xterm-helper-textarea')
  await input.focus()
  await page.evaluate(() =>
    (window as any).uesshReceive({
      type: 'output',
      chunks: { one: '\x1b[6n\x1b[5n' },
    }),
  )
  await expect
    .poll(() => calls(page))
    .toEqual(
      expect.arrayContaining([
        { method: 'sessions.reply', args: { id: 'one', text: '\x1b[1;1R' } },
        { method: 'sessions.reply', args: { id: 'one', text: '\x1b[0n' } },
      ]),
    )
  expect((await calls(page)).filter((c: any) => c.method === 'sessions.input')).toEqual([])
  await page.keyboard.press('a')
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'sessions.input', args: { id: 'one', text: 'a' } })
})

test('closing live workspaces requires confirmation and locking removes terminal contents', async ({
  page,
}) => {
  await boot(page, { sessions })
  await page.getByRole('button', { name: '关闭标签' }).click()
  await page.getByRole('button', { name: '取消', exact: true }).click()
  expect(await calls(page)).not.toContainEqual({ method: 'sessions.closeTab', args: { id: 'a' } })
  await page.getByRole('button', { name: '关闭标签' }).click()
  await page.getByRole('button', { name: '断开并关闭' }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'sessions.closeTab', args: { id: 'a' } })
  await page.evaluate(() =>
    (window as any).uesshReceive({
      type: 'state',
      state: {
        locale: 'zh',
        platform: 'macos',
        theme: 'dark',
        locked: true,
        settings: { hasPassword: true, locked: true },
      },
    }),
  )
  await expect(page.locator('.xterm')).toHaveCount(0)
  await expect(page.getByLabel('主密码', { exact: true })).toBeVisible()
})

test('changed host key presents both fingerprints and replies only on explicit consent', async ({ page }) => {
  await boot(page, {
    prompt: {
      id: 5,
      kind: 'fingerprint',
      data: {
        title: '指纹变更',
        type: 'ssh-ed25519',
        message: 'example.test',
        previous: 'old-key',
        fingerprint: 'new-key',
        accept: '信任并连接',
      },
    },
  })
  const dialog = page.getByRole('dialog')
  await expect(dialog).toContainText('old-key')
  await expect(dialog).toContainText('new-key')
  expect(await calls(page)).toEqual([])
  await dialog.getByRole('button', { name: '信任并连接' }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'answer', args: { id: 5, value: true } })
})

test('host picker searches groups, supports keyboard navigation and reports no matches', async ({ page }) => {
  const hosts = ['One', 'Two'].map((name, i) => ({
    id: 'h' + i,
    displayName: name,
    label: name,
    target: 'user@host' + i + '.test',
    groupId: 'g1',
    reach: 'up',
    address: 'host' + i + '.test',
  }))
  await boot(page, { workbench: { hosts, groups: [{ id: 'g1', name: 'My servers' }] } })
  await page.getByRole('button', { name: '新建终端' }).click()
  const dialog = page.getByRole('dialog')
  const query = dialog.getByPlaceholder('搜索主机')
  await query.fill('missing')
  await expect(dialog).toContainText('没有匹配的主机')
  await query.fill('servers')
  await expect(dialog).toContainText('My servers')
  await query.press('ArrowUp')
  await query.press('Enter')
  await expect.poll(() => calls(page)).toContainEqual({ method: 'sessions.open', args: { hostId: 'h1' } })
})

test('desktop drops report only the pane under the pointer and ignore open dialogs', async ({ page }) => {
  await boot(page, { sessions })
  const drop = () =>
    page.locator('[data-session="two"]').evaluate((el) => {
      const b = el.getBoundingClientRect()
      return (window as any).uesshDropTarget(
        'drop',
        (b.left + b.width / 2) / innerWidth,
        (b.top + b.height / 2) / innerHeight,
      )
    })
  await expect.poll(drop).toEqual({ id: 'two', terminal: true })
  await page.getByRole('button', { name: '关闭标签' }).click()
  await expect(page.getByRole('dialog')).toBeVisible()
  expect(await drop()).toBeNull()
})

test('unlock restores the terminal once even if output arrives during the snapshot', async ({ page }) => {
  await boot(page, { locked: true })
  await page.evaluate((sessions) => {
    const w = window as any
    w.uesshCall = async (method: string, { id }: any) => {
      if (method !== 'sessions.restore') return null
      w.uesshReceive({ type: 'output', sequence: 1, chunks: { [id]: 'old' } })
      w.uesshReceive({ type: 'output', sequence: 2, chunks: { [id]: 'new' } })
      return { text: 'old', sequence: 1, cols: 70, rows: 20 }
    }
    w.emit({ locked: false, sessions })
  }, sessions)
  const screen = page.locator('[data-session="one"] .xterm-rows')
  await expect(screen).toContainText('oldnew')
  await expect(screen).not.toContainText('oldold')
})
