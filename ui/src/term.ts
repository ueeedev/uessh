import { Terminal, type IDisposable, type ITheme } from '@xterm/xterm'
import { FitAddon } from '@xterm/addon-fit'
import '@xterm/xterm/css/xterm.css'
import { call, receive, type Message } from './bridge'

type Span = [number, number, number, string]
const dark: ITheme = {
  background: '#16171a',
  foreground: '#e1e3e6',
  cursor: '#cfdbff',
  selectionBackground: '#4164a999',
  black: '#333740',
  red: '#f47779',
  green: '#7fcb94',
  yellow: '#e7c372',
  blue: '#75a8ff',
  magenta: '#c397e4',
  cyan: '#75c7d0',
  white: '#dedfe3',
}
const light: ITheme = {
  background: '#ffffff',
  foreground: '#21232a',
  cursor: '#245dd3',
  selectionBackground: '#91b4f477',
  black: '#181921',
  red: '#bc282e',
  green: '#16713a',
  yellow: '#865a0d',
  blue: '#285bce',
  magenta: '#813ba5',
  cyan: '#047682',
  white: '#9096a0',
}

// Keys are session IDs, not positions in the split tree. Reparenting the
// same element preserves selection, scrollback, the alternate buffer and IME.
class Screen {
  readonly term: Terminal
  readonly element = document.createElement('div')
  readonly fit = new FitAddon()
  private colors: IDisposable[] = []
  private ready = false
  private pending: { text: string; spans: Span[]; sequence: number }[] = []
  private restoredThrough = -1
  private disposed = false
  constructor(
    readonly id: string,
    night: boolean,
    restore: boolean,
  ) {
    this.element.className = 'term-wrapper'
    const term = (this.term = new Terminal({
      allowProposedApi: true,
      scrollback: 10000,
      cursorBlink: true,
      cursorStyle: 'block',
      theme: night ? dark : light,
      fontSize: 14,
      lineHeight: 1.19,
      macOptionIsMeta: false,
      fontFamily: '"SFMono-Regular", Menlo, Consolas, "Liberation Mono", monospace',
      rightClickSelectsWord: false,
      scrollOnUserInput: true,
    }))
    term.loadAddon(this.fit)
    // xterm emits device replies synchronously through the same onData
    // event as keystrokes. Mark the parser turn and let the built-in
    // handlers answer. Matching the bytes alone would confuse e.g. Shift+F3
    // with a cursor position report.
    let answering = false
    const markQuery = () => {
      if (!answering) {
        answering = true
        queueMicrotask(() => {
          answering = false
        })
      }
      return false
    }
    for (const query of [
      { final: 'n' },
      { prefix: '?', final: 'n' },
      { final: 'c' },
      { prefix: '>', final: 'c' },
      { final: 't' },
      { intermediates: '$', final: 'p' },
      { prefix: '?', intermediates: '$', final: 'p' },
    ])
      term.parser.registerCsiHandler(query, markQuery)
    for (const code of [4, 10, 11, 12]) term.parser.registerOscHandler(code, markQuery)
    term.parser.registerDcsHandler({ intermediates: '$', final: 'q' }, markQuery)
    const send = (text: string) => {
      if (this.ready && !this.disposed)
        void call(answering ? 'sessions.reply' : 'sessions.input', { id, text })
    }
    term.onData(send)
    term.onBinary(send)
    term.onResize(({ cols, rows }) => {
      if (this.ready && !this.disposed) void call('sessions.size', { id, cols, rows })
    })
    term.attachCustomKeyEventHandler((e) => {
      if (e.metaKey && e.key.toLowerCase() === 'a') {
        e.preventDefault()
        if (e.type === 'keydown') term.selectAll()
        return false
      }
      const copy = (e.metaKey || (e.ctrlKey && e.shiftKey)) && e.key.toLowerCase() === 'c'
      const paste = (e.metaKey || (e.ctrlKey && e.shiftKey)) && e.key.toLowerCase() === 'v'
      if (!copy && !paste) return true
      e.preventDefault()
      if (e.type === 'keydown') {
        if (copy && term.hasSelection()) void call('sessions.copy', { text: term.getSelection() })
        if (paste) void call('sessions.paste', { id })
      }
      return false
    })
    this.ready = !restore
    if (restore)
      void call<{ text: string; sequence: number; cols: number; rows: number }>('sessions.restore', { id })
        .then((data) => {
          if (this.disposed) return
          const resume = () => {
            if (this.disposed) return
            this.ready = true
            for (const chunk of this.pending) this.write(chunk.text, chunk.spans, chunk.sequence)
            this.pending = []
            if (this.element.isConnected) {
              this.fit.fit()
              if (!data?.text) void call('sessions.size', { id, cols: term.cols, rows: term.rows })
            }
          }
          if (!data?.text) {
            resume()
            return
          }
          this.restoredThrough = data.sequence
          term.resize(data.cols, data.rows)
          term.write(data.text, resume)
        })
        .catch((error) => {
          if (!this.disposed) {
            this.ready = true
            this.pending = []
            throw error
          }
        })
  }
  show(element: HTMLElement) {
    element.appendChild(this.element)
    if (!this.term.element) this.term.open(this.element)
    this.fit.fit()
    this.term.refresh(0, this.term.rows - 1)
  }
  write(text: string, spans: Span[] = [], sequence = Number.MAX_SAFE_INTEGER) {
    if (sequence <= this.restoredThrough) return
    if (!this.ready) {
      this.pending.push({ text, spans, sequence })
      return
    }
    this.term.write(text, () => {
      if (this.disposed) return
      for (const c of this.colors) c.dispose()
      this.colors = []
      if (this.term.buffer.active.type !== 'normal') return
      for (const [row, x, width, foregroundColor] of spans) {
        const marker = this.term.registerMarker(row)
        if (!marker) continue
        const d = this.term.registerDecoration({ marker, x, width, foregroundColor })
        if (d) this.colors.push(d)
        this.colors.push(marker)
      }
    })
  }
  theme(night: boolean) {
    this.term.options.theme = night ? dark : light
  }
  dispose() {
    this.disposed = true
    this.term.dispose()
    this.element.remove()
  }
}

export const screens = new Map<string, Screen>()
let previousTheme = '',
  initial = true
const early = new Map<string, { text: string; spans: Span[]; sequence: number }[]>()
receive((m) => {
  if (m.type === 'output') {
    for (const [id, chunk] of Object.entries(m.chunks as Record<string, string>)) {
      const screen = screens.get(id)
      if (screen) screen.write(chunk, m.spans?.[id], m.sequence)
      else {
        if (!early.has(id)) early.set(id, [])
        early.get(id)!.push({ text: chunk, spans: m.spans?.[id], sequence: m.sequence })
      }
    }
    return
  }
  if (m.type !== 'state') return
  const state: Message = m.state
  const items = state.sessions?.items ?? {}
  for (const [id, screen] of screens)
    if (!items[id]) {
      screen.dispose()
      screens.delete(id)
    }
  if (state.locked) {
    initial = true
    early.clear()
    return
  }
  for (const id of Object.keys(items)) {
    if (!screens.has(id)) screens.set(id, new Screen(id, state.theme === 'dark', initial))
    const s = screens.get(id)!
    if (previousTheme !== state.theme) s.theme(state.theme === 'dark')
    for (const chunk of early.get(id) ?? []) s.write(chunk.text, chunk.spans, chunk.sequence)
  }
  early.clear()
  previousTheme = state.theme
  initial = false
})
