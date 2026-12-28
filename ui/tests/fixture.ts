import { type Page } from '@playwright/test'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

// Load the same offline production asset as the desktop web view. Only the
// native command boundary is substituted, never the React components.
export async function boot(page: Page, overrides: Record<string, unknown> = {}) {
  page.on('pageerror', (e) => console.error(e.message.slice(0, 300)))
  await page.goto(pathToFileURL(resolve('../assets/arc/index.html')).href)
  await page.evaluate((overrides) => {
    const w = window as any
    w.calls = []
    w.uesshCall = async (method: string, args: any = {}) => {
      w.calls.push({ method, args })
      return null
    }
    const proxy = { mode: 'system', scheme: 'http', host: '', port: 7890, username: '' }
    const state: any = {
      locale: 'zh',
      theme: 'light',
      platform: 'macos',
      locked: false,
      settings: {
        autoCheckUpdates: false,
        hasPassword: false,
        themeMode: 'system',
        language: 'zh',
        autoLockMinutes: 15,
        runInBackground: true,
        showHostOverview: true,
        checkIntervalSeconds: 30,
        checkMethod: 'sshPort',
        autoReconnect: true,
        reconnectAttempts: 3,
        reconnectDelaySeconds: 5,
        syntaxHighlight: true,
        highlightDefaults: {},
        highlightColors: {},
        aiProxy: proxy,
        sshProxy: proxy,
        openPanels: [],
        panelSplit: 0.5,
        infoPanelWidth: 320,
        showFilePanel: false,
        fileViewMode: 'list',
        filePanelHeight: 240,
      },
      sessions: { home: true, tab: null, active: null, tabs: [], items: {} },
      workbench: {
        hosts: [],
        groups: [],
        keys: [],
        routes: [],
        forwards: [],
        geo: {},
        loading: {},
        errors: {},
        checks: true,
        overview: true,
      },
      assistant: {
        editors: [],
        editorId: null,
        snippets: [],
        mcp: {
          enabled: false,
          mode: 'readOnlyAuto',
          port: 37821,
          endpoint: 'http://127.0.0.1:37821/mcp',
          sse: 'http://127.0.0.1:37821/sse',
        },
        providers: [],
        history: [],
        mode: 'autoReadOnly',
        messages: [],
      },
      files: { jobs: [] },
    }
    w.emit = (patch: any) => {
      for (const [k, v] of Object.entries(patch))
        state[k] = v && typeof v === 'object' && !Array.isArray(v) ? { ...state[k], ...v } : v
      w.uesshReceive({ type: 'state', state: { ...state } })
    }
    w.emit(overrides)
    w.dispatchEvent(new Event('uessh-ready'))
  }, overrides)
}
