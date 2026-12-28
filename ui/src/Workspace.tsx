import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
  type DragEvent,
  type PointerEvent,
} from 'react'
import {
  ArrowUpRight,
  Braces,
  Columns2,
  Copy,
  ClipboardPaste,
  Expand,
  Files as FilesIcon,
  GripHorizontal,
  Info as InfoIcon,
  Maximize2,
  Minimize2,
  Radio,
  Rows2,
  Scale,
  Sparkles,
  Trash2,
  X,
} from 'lucide-react'
import { call, t, useApp } from './bridge'
import { screens } from './term'
import { Button, Dialog } from './ui'
import { AiPanel, Snippets } from './Assistant'
import { Files, dropFiles } from './Files'
import { Info } from './Info'
import './workspace.css'

export type PickerTarget = { id?: string; side?: string }
export type Session = {
  id: string
  label: string
  target: string
  local: boolean
  onion: boolean
  route: string
  status: string
  error?: string
  attempt: number
  total: number
  retryAt?: number
  title?: string
}
export type Layout = { id: string } | { axis: 'row' | 'column'; children: Layout[]; weights: number[] }
export type Tab = {
  id: string
  name?: string
  number?: number
  focused: string
  panes: string[]
  layout: Layout
  zoomed?: string
  broadcast: boolean
}
type Controls = { tab: Tab; pick: (target: PickerTarget) => void; close: (id: string) => void }

function resize(e: PointerEvent, axis: 'x' | 'y', change: (delta: number) => void, save: () => void) {
  e.preventDefault()
  const start = axis === 'x' ? e.clientX : e.clientY
  const move = (event: globalThis.PointerEvent) =>
    change((axis === 'x' ? event.clientX : event.clientY) - start)
  const end = () => {
    document.removeEventListener('pointermove', move)
    document.removeEventListener('pointerup', end)
    document.removeEventListener('pointercancel', end)
    save()
  }
  document.addEventListener('pointermove', move)
  document.addEventListener('pointerup', end)
  document.addEventListener('pointercancel', end)
}

function Retry({ s }: { s: Session }) {
  const [now, tick] = useState(Date.now)
  useEffect(() => {
    if (!s.retryAt) return
    const timer = setInterval(() => tick(Date.now()), 500)
    return () => clearInterval(timer)
  }, [s.retryAt])
  if (s.status === 'connected') return null
  const countdown = s.retryAt ? Math.max(0, Math.ceil((s.retryAt - now) / 1000)) : 0
  const retrying = s.status === 'connecting' && s.attempt > 0
  return (
    <div className="row retry">
      <i className={'conn ' + s.status} />
      <span>
        {s.retryAt || retrying
          ? t('尝试重连', 'Reconnecting') +
            ' ' +
            s.attempt +
            '/' +
            s.total +
            (retrying ? '' : ' · ' + countdown + 's')
          : s.status === 'connecting'
            ? t('正在连接', 'Connecting') + ' ' + s.target
            : s.error || t('已断开', 'Disconnected')}
      </span>
      <div className="spacer" />
      {(!!s.retryAt || retrying) && (
        <Button onClick={() => call('sessions.cancel', { id: s.id })}>{t('取消', 'Cancel')}</Button>
      )}
      {s.status !== 'connecting' && (
        <Button onClick={() => call('sessions.reconnect', { id: s.id })}>{t('重新连接', 'Reconnect')}</Button>
      )}
    </div>
  )
}

function Pane({ id, tab, close, pick }: Controls & { id: string }) {
  const app = useApp(),
    s: Session = app.sessions.items[id]
  const ref = useRef<HTMLDivElement>(null)
  const [menu, show] = useState(false)
  const [side, over] = useState('')
  const focused = tab.focused === id
  const split = tab.panes.length > 1
  useLayoutEffect(() => {
    const el = ref.current!,
      screen = screens.get(id)
    if (!screen) return
    screen.show(el)
    const observer = new ResizeObserver(() => {
      if (el.clientWidth > 10 && el.clientHeight > 10) screen.fit.fit()
    })
    observer.observe(el)
    return () => {
      observer.disconnect()
      if (el.contains(screen.element)) screen.element.remove()
    }
  }, [id])
  useEffect(() => {
    if (!focused || app.prompt || menu) return
    const frame = requestAnimationFrame(() => {
      if (!document.querySelector('[role=dialog]')) screens.get(id)?.term.focus()
    })
    return () => cancelAnimationFrame(frame)
  }, [focused, id, app.prompt?.id, menu, s.status])
  function dragSide(e: DragEvent) {
    if (e.dataTransfer.types.includes('Files')) return 'files'
    if (!e.dataTransfer.types.some((x) => x === 'uessh-tab' || x === 'uessh-pane')) return ''
    const b = e.currentTarget.getBoundingClientRect()
    const x = (e.clientX - b.left) / b.width,
      y = (e.clientY - b.top) / b.height
    const distance = Math.min(x, 1 - x, y, 1 - y)
    return distance > 0.33
      ? 'center'
      : distance === x
        ? 'left'
        : distance === y
          ? 'top'
          : distance === 1 - x
            ? 'right'
            : 'bottom'
  }
  async function drop(e: DragEvent) {
    e.preventDefault()
    const side = dragSide(e)
    over('')
    if (side === 'files') {
      await dropFiles(id, e.dataTransfer, true)
      return
    }
    const tabId = e.dataTransfer.getData('uessh-tab'),
      pane = e.dataTransfer.getData('uessh-pane')
    if (!side || (!tabId && !pane)) return
    const moved = await call(tabId ? 'sessions.merge' : 'sessions.movePane', {
      id: tabId || pane,
      target: id,
      side,
    })
    if (!moved && tabId !== tab.id && pane !== id)
      throw Error(t('无法在此处合并窗格', 'Could not merge panes here'))
  }
  const term = screens.get(id)?.term
  const action = (fn: () => unknown) => () => {
    show(false)
    fn()
  }
  return (
    <section
      className={'pane ' + (focused && split ? 'focused' : '')}
      data-session={id}
      onPointerDown={() => {
        if (!focused) void call('sessions.focus', { id })
      }}
      onDragOver={(e) => {
        e.preventDefault()
        over(dragSide(e))
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node)) over('')
      }}
      onDrop={drop}
    >
      {split && (
        <div
          className="row pane-label"
          draggable
          onDragStart={(e) => e.dataTransfer.setData('uessh-pane', id)}
          onDoubleClick={() => call('sessions.zoom', { id })}
        >
          <GripHorizontal size={14} />
          <i className={'conn ' + s.status} />
          <span>{s.label}</span>
          <div className="spacer" />
          <button title={t('拆分为标签', 'Detach')} onClick={() => call('sessions.detach', { id })}>
            <ArrowUpRight size={13} />
          </button>
          <button title={t('缩放', 'Zoom')} onClick={() => call('sessions.zoom', { id })}>
            {tab.zoomed ? <Minimize2 size={13} /> : <Maximize2 size={13} />}
          </button>
          <button title={t('关闭', 'Close')} onClick={() => close(id)}>
            <X size={13} />
          </button>
        </div>
      )}
      <Retry s={s} />
      <div
        ref={ref}
        className="terminal"
        onContextMenu={(e) => {
          if (term?.modes.mouseTrackingMode === 'none' || e.shiftKey) {
            e.preventDefault()
            show(true)
          }
        }}
      />
      {side && (
        <div className={'drop-region ' + side}>
          {side === 'files' ? t('松开上传到终端目录', 'Drop in terminal directory') : null}
        </div>
      )}
      {menu && (
        <Dialog title={s.label} onClose={() => show(false)}>
          <div className="term-menu">
            <Button
              disabled={!term?.hasSelection()}
              onClick={action(() => call('sessions.copy', { text: term?.getSelection() }))}
            >
              <Copy size={14} />
              {t('复制', 'Copy')}
            </Button>
            <Button onClick={action(() => call('sessions.paste', { id }))}>
              <ClipboardPaste size={14} />
              {t('粘贴', 'Paste')}
            </Button>
            <Button
              onClick={action(() => {
                term?.clear()
                void call('sessions.clear', { id })
              })}
            >
              <Trash2 size={14} />
              {t('清屏', 'Clear')}
            </Button>
            <Button onClick={action(() => pick({ id, side: 'right' }))}>
              <Columns2 size={14} />
              {t('向右分屏', 'Split right')}
            </Button>
            <Button onClick={action(() => pick({ id, side: 'bottom' }))}>
              <Rows2 size={14} />
              {t('向下分屏', 'Split down')}
            </Button>
            {split && (
              <Button onClick={action(() => call('sessions.zoom', { id }))}>
                <Expand size={14} />
                {t('缩放', 'Zoom')}
              </Button>
            )}
            {split && (
              <Button onClick={action(() => call('sessions.broadcast', { id: tab.id }))}>
                <Radio size={14} />
                {tab.broadcast ? t('停止广播', 'Stop broadcast') : t('广播输入', 'Broadcast')}
              </Button>
            )}
            {split && (
              <Button onClick={action(() => call('sessions.detach', { id }))}>
                <ArrowUpRight size={14} />
                {t('拆分为标签', 'Detach')}
              </Button>
            )}
            <Button variant="danger" onClick={action(() => close(id))}>
              <X size={14} />
              {t('关闭窗格', 'Close pane')}
            </Button>
          </div>
        </Dialog>
      )}
    </section>
  )
}

function LayoutView({ layout, path, ...props }: Controls & { layout: Layout; path: number[] }): ReactNode {
  if ('id' in layout) return <Pane key={layout.id} {...props} id={layout.id} />
  const row = layout.axis === 'row'
  return (
    <div className={'split ' + layout.axis}>
      {layout.children.map((child, i) => (
        <div className="split-item" key={i} style={{ flexGrow: layout.weights[i] }}>
          <LayoutView {...props} layout={child} path={[...path, i]} />
          {i < layout.children.length - 1 && (
            <div
              className="seam"
              onDoubleClick={() => call('sessions.equal', { id: props.tab.id })}
              onPointerDown={(e) => {
                const left = e.currentTarget.parentElement!,
                  right = left.nextElementSibling as HTMLElement
                const size = row ? left.parentElement!.clientWidth : left.parentElement!.clientHeight
                const weights = [...layout.weights],
                  sum = weights[i] + weights[i + 1]
                resize(
                  e,
                  row ? 'x' : 'y',
                  (delta) => {
                    weights[i] = Math.max(sum * 0.12, Math.min(sum * 0.88, layout.weights[i] + delta / size))
                    weights[i + 1] = sum - weights[i]
                    left.style.flexGrow = String(weights[i])
                    right.style.flexGrow = String(weights[i + 1])
                  },
                  () => {
                    void call('sessions.resizeSplit', { id: props.tab.id, path, weights })
                  },
                )
              }}
            />
          )}
        </div>
      ))}
    </div>
  )
}

function setting(key: string, value: unknown) {
  void call('settings.set', { key, value })
}
export function Workspace(props: Controls & { preview?: boolean }) {
  const { settings: s } = useApp()
  const { tab, pick } = props
  const id = tab.focused
  const open = (name: string) => s.openPanels.includes(name)
  const top = open('info') || open('snippets'),
    ai = open('ai')
  const split = tab.panes.length > 1
  const tools = [
    ['info', InfoIcon, t('主机信息', 'System information')],
    ['snippets', Braces, t('片段', 'Snippets')],
    ['ai', Sparkles, t('AI 助手', 'AI assistant')],
    ['files', FilesIcon, t('文件', 'Files')],
  ] as const
  function sash(event: PointerEvent, key: string) {
    const owner = event.currentTarget.parentElement!
    const vertical = key !== 'infoPanelWidth'
    const span = vertical ? owner.clientHeight : owner.clientWidth
    const fraction = key === 'panelSplit'
    let value = Number(s[key])
    resize(
      event,
      vertical ? 'y' : 'x',
      (delta) => {
        value = fraction
          ? Math.max(0.15, Math.min(0.85, s[key] + delta / span))
          : Math.max(vertical ? 120 : 250, Math.min(span * 0.75, s[key] - delta))
        owner.style.setProperty('--' + key, fraction ? value * 100 + '%' : value + 'px')
      },
      () => setting(key, value),
    )
  }
  if (props.preview)
    return (
      <div className="workspace">
        <div className="terminal-stack">
          <div className="workspace-content">
            <LayoutView {...props} path={[]} layout={tab.zoomed ? { id: tab.zoomed } : tab.layout} />
          </div>
        </div>
      </div>
    )
  return (
    <div className="workspace" style={{ '--infoPanelWidth': s.infoPanelWidth + 'px' } as React.CSSProperties}>
      <div
        className="terminal-stack"
        style={{ '--filePanelHeight': s.filePanelHeight + 'px' } as React.CSSProperties}
      >
        <div className="workspace-content">
          <LayoutView {...props} path={[]} layout={tab.zoomed ? { id: tab.zoomed } : tab.layout} />
        </div>
        {s.showFilePanel && (
          <>
            <div
              className="sash horizontal"
              onDoubleClick={() => setting('filePanelHeight', 280)}
              onPointerDown={(e) => sash(e, 'filePanelHeight')}
            />
            <div className="files-area">
              <Files id={id} key={id} />
            </div>
          </>
        )}
      </div>
      {(top || ai) && (
        <>
          <div
            className="sash"
            onDoubleClick={() => setting('infoPanelWidth', 300)}
            onPointerDown={(e) => sash(e, 'infoPanelWidth')}
          />
          <aside
            className="sidepanels"
            style={{ '--panelSplit': s.panelSplit * 100 + '%' } as React.CSSProperties}
          >
            {top && (
              <div className={'side-content ' + (ai ? 'half' : '')}>
                {open('info') ? <Info id={id} key={id} /> : <Snippets sessionId={id} />}
              </div>
            )}
            {top && ai && (
              <div
                className="sash horizontal"
                onDoubleClick={() => setting('panelSplit', 0.5)}
                onPointerDown={(e) => sash(e, 'panelSplit')}
              />
            )}
            {ai && (
              <div className="side-content">
                <AiPanel sessionId={id} key={id} />
              </div>
            )}
          </aside>
        </>
      )}
      <aside className="rail">
        <Button
          className="icon"
          variant="ghost"
          title={t('向右分屏', 'Split right')}
          onClick={() => pick({ id, side: 'right' })}
        >
          <Columns2 size={17} />
        </Button>
        <Button
          className="icon"
          variant="ghost"
          title={t('向下分屏', 'Split down')}
          onClick={() => pick({ id, side: 'bottom' })}
        >
          <Rows2 size={17} />
        </Button>
        {split && (
          <>
            <Button
              className="icon"
              variant="ghost"
              title={t('等分窗格', 'Equalize')}
              onClick={() => call('sessions.equal', { id: tab.id })}
            >
              <Scale size={17} />
            </Button>
            <Button
              className="icon broadcast"
              variant="ghost"
              title={t('广播输入', 'Broadcast input')}
              aria-pressed={tab.broadcast}
              onClick={() => call('sessions.broadcast', { id: tab.id })}
            >
              <Radio size={17} />
            </Button>
          </>
        )}
        <div className="spacer" />
        {tools.map(([name, Icon, title]) => (
          <Button
            key={name}
            variant="ghost"
            className="icon"
            title={title}
            aria-pressed={name === 'files' ? s.showFilePanel : open(name)}
            onClick={() =>
              name === 'files'
                ? setting('showFilePanel', !s.showFilePanel)
                : call('sessions.panel', { panel: name })
            }
          >
            <Icon size={18} />
          </Button>
        ))}
      </aside>
    </div>
  )
}
