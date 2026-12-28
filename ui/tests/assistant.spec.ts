import { test, expect, type Page } from '@playwright/test'
import { boot } from './fixture'

const calls = (page: Page) => page.evaluate(() => (window as any).calls)
const settings = async (page: Page, section: string) => {
  await page.locator('[data-page="settings"]').click()
  await page.locator('nav[aria-label="设置"]').getByRole('button', { name: section, exact: true }).click()
}

test('AI provider requires a key and saves custom endpoint and model IDs', async ({ page }) => {
  await boot(page)
  await settings(page, 'AI 助手')
  await page.getByRole('button', { name: '自定义服务商' }).click()
  const dialog = page.getByRole('dialog')
  await dialog.getByLabel('服务商名称').fill('Local test')
  await dialog.getByLabel('接口地址').fill('http://localhost:11434/v1')
  await dialog.getByLabel('附加模型 ID').fill('local-1, local-2')
  const save = dialog.getByRole('button', { name: '保存', exact: true })
  await expect(save).toBeDisabled()
  await dialog.getByLabel('API Key').fill('fixture-only')
  await save.click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'assistant.saveProvider',
      args: {
        id: '',
        name: 'Local test',
        key: 'fixture-only',
        baseUrl: 'http://localhost:11434/v1',
        protocol: 'openai',
        models: 'local-1, local-2',
      },
    })
})

test('MCP validates the port and only enables on explicit request', async ({ page }) => {
  await boot(page)
  await settings(page, 'MCP 服务')
  const port = page.getByLabel('端口', { exact: true })
  const apply = page.getByRole('button', { name: '应用', exact: true })
  await expect(port).toHaveValue('37821')
  await port.fill('5')
  await expect(apply).toBeDisabled()
  await port.fill('44555')
  await apply.click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'assistant.mcpSettings', args: { port: 44555 } })
  await page.getByRole('switch', { name: '本机 MCP 服务' }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'assistant.mcpSettings', args: { enabled: true } })
})

test('MCP shows a host mutation summary without credential values and supports denying', async ({ page }) => {
  await boot(page, {
    prompt: {
      id: 11,
      kind: 'assistant.mcp',
      data: {
        type: 'update',
        host: 'Atlas',
        target: 'example.test',
        auth: 'key',
        fields: ['username', 'password'],
        clear: true,
      },
    },
  })
  const dialog = page.getByRole('dialog')
  await expect(dialog).toContainText('Atlas')
  await expect(dialog).toContainText('用户名')
  await expect(dialog).toContainText('将清除已有凭据')
  await dialog.getByRole('button', { name: '拒绝' }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'answer', args: { id: 11, value: false } })
})

test('snippet load errors block creation and offer a retry', async ({ page }) => {
  await boot(page, { assistant: { snippetsError: true } })
  await page.locator('[data-page="snippets"]').click()
  const add = page.getByRole('button', { name: '新建片段' })
  await expect(add).toBeDisabled()
  await expect(page.getByRole('alert')).toContainText('snippets.json')
  await page.getByRole('button', { name: '重试' }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'assistant.retrySnippets', args: {} })
  await page.evaluate(() => (window as any).emit({ assistant: { snippetsError: false } }))
  await expect(add.first()).toBeEnabled()
})

test('snippet variables are sent to the initially selected terminal', async ({ page }) => {
  await boot(page, {
    assistant: {
      connected: true,
      sessionId: 'first',
      host: 'Atlas',
      snippets: [
        { id: 'hello', name: '问候', language: 'shell', content: 'echo {{名字}}', vars: ['名字'] },
        { id: 'other', name: '当前目录', language: 'shell', content: 'pwd', vars: [] },
      ],
    },
  })
  await page.locator('[data-page="snippets"]').click()
  await page.getByPlaceholder('搜索名称或代码').fill('echo')
  await expect(page.locator('.as-snippet')).toHaveCount(1)
  await page.locator('.as-snippet').getByRole('button', { name: '运行' }).click()
  const dialog = page.getByRole('dialog')
  await dialog.getByLabel('名字').fill('hello')
  await dialog.getByRole('button', { name: '运行' }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'assistant.runSnippet',
      args: { id: 'hello', sessionId: 'first', execute: true, values: { 名字: 'hello' } },
    })
})

test('CodeMirror editor reports draft metadata and saves the actual contents with Ctrl+S', async ({
  page,
}) => {
  await boot(page, {
    assistant: { editorId: 'x', editors: [{ id: 'x', title: 'untitled.sh', dirty: false }] },
  })
  const editor = page.locator('.as-editor')
  const name = editor.getByLabel('名称', { exact: true })
  await name.fill('inspect')
  await editor.locator('.cm-content').click()
  await page.keyboard.insertText('pwd')
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'assistant.editorMeta',
      args: { id: 'x', name: 'inspect', language: 'shell', dirty: true },
    })
  await page.keyboard.press('Control+s')
  await expect
    .poll(() => calls(page))
    .toContainEqual({
      method: 'assistant.saveSnippet',
      args: { id: 'x', name: 'inspect', language: 'shell', group: '', description: '', content: 'pwd' },
    })
})

const session = {
  home: false,
  active: 'one',
  tab: 'a',
  tabs: [{ id: 'a', focused: 'one', panes: ['one'], layout: { id: 'one' }, broadcast: false }],
  items: { one: { id: 'one', label: 'Atlas', target: 'example.test', status: 'connected', connectedAt: 1 } },
}

test('chat tool approval keeps the target, command and session consistent', async ({ page }) => {
  await boot(page, {
    sessions: session,
    settings: { openPanels: ['ai'], infoPanelWidth: 340 },
    assistant: {
      connected: true,
      sessionId: 'one',
      busy: true,
      host: 'Atlas',
      messages: [
        {
          user: false,
          model: 'demo',
          text: '读取信息',
          tools: [
            {
              id: 'tool1',
              command: 'pwd',
              host: 'Atlas',
              readOnly: true,
              state: 'waiting',
            },
          ],
        },
      ],
    },
  })
  const request = page.locator('.as-tool')
  await expect(request).toContainText('Atlas')
  await expect(request).toContainText('pwd')
  await request.getByRole('button', { name: '允许', exact: true }).click()
  await expect
    .poll(() => calls(page))
    .toContainEqual({ method: 'assistant.chat', args: { action: 'approve', sessionId: 'one', id: 'tool1' } })
  await page.getByRole('button', { name: '关闭助手' }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'sessions.panel', args: { panel: 'ai' } })
})

test('info refreshes only while connected and exposes all four tabs', async ({ page }) => {
  await boot(page, {
    sessions: session,
    settings: { openPanels: ['info'], infoPanelWidth: 270 },
  })
  const panel = page.locator('.info-panel')
  await expect.poll(() => calls(page)).toContainEqual({ method: 'sessions.stats', args: { id: 'one' } })
  await expect(panel.getByRole('tab')).toHaveCount(4)
  await panel.getByRole('tab', { name: '磁盘' }).click()
  await expect(panel.getByRole('tab', { name: '磁盘' })).toHaveAttribute('aria-selected', 'true')
  const refresh = panel.getByRole('button', { name: '刷新系统信息' })
  await refresh.click()
  await expect
    .poll(async () => (await calls(page)).filter((c: any) => c.method === 'sessions.stats').length)
    .toBeGreaterThanOrEqual(2)
  await page.evaluate((state) => (window as any).emit(state), {
    sessions: { ...session, items: { one: { ...session.items.one, status: 'closed' } } },
  })
  await expect(refresh).toBeDisabled()
  await expect(panel).toContainText('连接后显示系统信息')
  await panel.getByRole('button', { name: '关闭信息面板' }).click()
  await expect.poll(() => calls(page)).toContainEqual({ method: 'sessions.panel', args: { panel: 'info' } })
})
