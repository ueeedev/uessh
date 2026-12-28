import { useEffect, useRef, useState, type MouseEvent, type ReactNode } from 'react'
import { createRoot } from 'react-dom/client'
import { MotionConfig, motion } from 'motion/react'
import {
  ArrowLeftRight,
  CodeXml,
  Eye,
  EyeOff,
  Fingerprint,
  KeyRound,
  Layers,
  LayoutGrid,
  LockKeyhole,
  Maximize2,
  Minus,
  Plus,
  Search,
  Server,
  Settings2,
  ShieldAlert,
  SquareTerminal,
  X,
} from 'lucide-react'
import logo from '../../assets/branding/logo.png'
import './components/arc/foundation.css'
import { ToastStackProvider, ToastStack, useToastStack } from './components/arc/toast-stack/toast-stack'
import { call, t, useApp, type Message } from './bridge'
import { Button, Dialog, Input, Progress } from './ui'
import { Workbench, Reach, sections } from './Workbench'
import { LockScreen, Settings, UpdateDialog } from './Settings'
import { AssistantPrompt, Snippets, SnippetEditor } from './Assistant'
import { Workspace, type PickerTarget, type Session, type Tab } from './Workspace'
import './app.css'

const menu = [
  ['hosts', Server, '主机', 'Hosts'],
  ['onion', Layers, '洋葱连接', 'Onion routes'],
  ['keys', KeyRound, '密钥', 'Keys'],
  ['snippets', CodeXml, '片段', 'Snippets'],
  ['forwarding', ArrowLeftRight, '端口转发', 'Port forwarding'],
  ['local', SquareTerminal, '本地终端', 'Local terminal'],
  ['settings', Settings2, '设置', 'Settings'],
] as const

function Navigation({ page, select }: { page: string; select: (p: string) => void }) {
  const app = useApp()
  const count = app.workbench.forwards.filter((f: Message) => f.status === 'running').length
  return (
    <aside className="sidebar">
      <div className="brand">
        <img src={logo} draggable={false} alt="" />
        uessh
      </div>
      <nav>
        {menu.map(([id, Icon, zh, en]) => (
          <button
            key={id}
            data-page={id}
            aria-current={page === id ? 'page' : undefined}
            onClick={() => (id === 'local' ? call('sessions.local') : select(id))}
          >
            {page === id && (
              <motion.span
                className="nav-active"
                layoutId="nav-active"
                transition={{ type: 'spring', duration: 0.23, bounce: 0 }}
              />
            )}
            <Icon size={17} />
            <span>{t(zh, en)}</span>
            {id === 'forwarding' && count > 0 && <small>{count}</small>}
          </button>
        ))}
      </nav>
    </aside>
  )
}

function Frame({ children }: { children?: ReactNode }) {
  const { platform, locked, settings } = useApp()
  function drag(e: MouseEvent<HTMLElement>) {
    if (e.button !== 0 || (e.target as Element).closest('button,input,[draggable=true]')) return
    void call(e.detail === 2 ? 'window.maximize' : 'window.drag')
  }
  return (
    <header className={'window-header ' + platform} onMouseDown={drag}>
      {children}
      <div className="spacer" />
      {!locked && settings.hasPassword && (
        <Button
          className="icon"
          title={t('锁定', 'Lock')}
          variant="ghost"
          onClick={() => call('settings.lock')}
        >
          <LockKeyhole size={15} />
        </Button>
      )}
      {platform === 'windows' && (
        <div className="caption">
          <button aria-label={t('最小化', 'Minimize')} onClick={() => call('window.minimize')}>
            <Minus size={14} />
          </button>
          <button
            aria-label={t('最大化或还原', 'Maximize or restore')}
            onClick={() => call('window.maximize')}
          >
            <Maximize2 size={13} />
          </button>
          <button aria-label={t('关闭', 'Close')} onClick={() => call('window.close')}>
            <X size={16} />
          </button>
        </div>
      )}
    </header>
  )
}

function Prompt({ prompt }: { prompt: Message }) {
  const { id, kind, data } = prompt
  const [text, setText] = useState('')
  const [show, toggle] = useState(false)
  const respond = (value: unknown) => {
    void call('answer', { id, value })
  }
  if (kind.startsWith('assistant.')) return <AssistantPrompt kind={kind} data={data} respond={respond} />
  const secret = kind === 'secret',
    overwrite = kind === 'overwrite'
  return (
    <Dialog
      title={data.title}
      onClose={() => respond(null)}
      footer={
        <>
          <Button variant="ghost" onClick={() => respond(null)}>
            {t('取消', 'Cancel')}
          </Button>
          {overwrite && <Button onClick={() => respond(false)}>{t('跳过', 'Skip')}</Button>}
          <Button
            variant={data.previous || overwrite ? 'danger' : 'primary'}
            onClick={() => respond(secret ? text : true)}
          >
            {data.accept ?? (overwrite ? t('替换', 'Replace') : t('确定', 'OK'))}
          </Button>
        </>
      }
    >
      <div className="stack">
        <div className="row">
          {data.previous ? <ShieldAlert color="var(--danger)" /> : !secret && !overwrite && <Fingerprint />}
          <span className="prompt-message">{data.message}</span>
        </div>
        {secret ? (
          <div className="row secret">
            <Input
              aria-label={data.title}
              autoFocus
              type={show ? 'text' : 'password'}
              value={text}
              onChange={(e) => setText(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && !e.nativeEvent.isComposing) respond(text)
              }}
            />
            <Button
              variant="ghost"
              className="icon"
              title={t('显示或隐藏', 'Show or hide')}
              onClick={() => toggle(!show)}
            >
              {show ? <EyeOff /> : <Eye />}
            </Button>
          </div>
        ) : (
          !overwrite && (
            <>
              {data.previous && (
                <div>
                  {t('原指纹', 'Previous')} · {data.previousType}
                  <code className="fingerprint old">{data.previous}</code>
                </div>
              )}
              <div>
                {data.type}
                <code className="fingerprint">{data.fingerprint}</code>
              </div>
            </>
          )
        )}
      </div>
    </Dialog>
  )
}

function Picker({ target, close, create }: { target: PickerTarget; close: () => void; create: () => void }) {
  const { workbench } = useApp()
  const [query, setQuery] = useState('')
  const [highlight, setHighlight] = useState(0)
  const list = useRef<HTMLDivElement>(null)
  const search = query.trim().toLowerCase()
  const local = t('本地终端', 'Local terminal')
  const loadingHosts = workbench.loading?.hosts
  const hostError = workbench.errors?.hosts
  const groups = loadingHosts || hostError ? [] : sections(workbench, search).filter((s) => s.list.length)
  const options = groups.flatMap((g) => g.list.map((h) => h.id))
  const includeLocal = (local + ' localhost').toLowerCase().includes(search)
  if (includeLocal) options.push('uessh-local')
  const selected = options[highlight] ?? options[0]
  function open(hostId: string) {
    close()
    void call('sessions.open', { ...target, hostId })
  }
  useEffect(() => {
    list.current?.querySelector('[aria-current=true]')?.scrollIntoView({ block: 'nearest' })
  }, [selected])
  function props(id: string) {
    return {
      'aria-current': selected === id,
      onClick: () => open(id),
      onMouseMove: () => setHighlight(options.indexOf(id)),
    }
  }
  return (
    <Dialog title={t('打开终端', 'Open terminal')} onClose={close}>
      <div className="row pick-search">
        <Search size={16} />
        <Input
          placeholder={t('搜索主机', 'Search hosts')}
          autoFocus
          value={query}
          onChange={(e) => {
            setQuery(e.target.value)
            setHighlight(0)
          }}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing || !options.length) return
            if (e.key === 'Enter') {
              e.preventDefault()
              open(selected)
            }
            if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
              e.preventDefault()
              setHighlight(
                (options.indexOf(selected) + (e.key === 'ArrowUp' ? -1 : 1) + options.length) %
                  options.length,
              )
            }
          }}
        />
      </div>
      <div ref={list} className="pick-list">
        {groups.map(({ group, list }) => (
          <div key={group.id}>
            {workbench.groups.length > 0 && <div className="pick-group muted">{group.name}</div>}
            {list.map((h) => (
              <button key={h.id} {...props(h.id)}>
                <Server size={16} />
                <span className="wb-cut">{h.displayName}</span>
                {workbench.checks && <Reach host={h} />}
                <small className="wb-cut">{h.target}</small>
              </button>
            ))}
          </div>
        ))}
        {includeLocal && (
          <button {...props('uessh-local')}>
            <SquareTerminal size={16} />
            {local}
          </button>
        )}
        {hostError ? (
          <div className="pick-group wb-error" role="alert">
            {t('读取主机列表失败', "Couldn't load hosts")}
          </div>
        ) : loadingHosts ? (
          <div className="pick-group muted">{t('读取中…', 'Loading…')}</div>
        ) : !options.length ? (
          <div className="pick-group muted">{t('没有匹配的主机', 'No matching hosts')}</div>
        ) : null}
        {!loadingHosts && !hostError && !workbench.hosts.length && (
          <button onClick={create}>
            <Plus size={16} />
            {t('添加 SSH 主机', 'Add SSH host')}
          </button>
        )}
      </div>
    </Dialog>
  )
}

type Close = { id: string; tab: boolean; name: string }
type EditorTab = { id: string; title: string; dirty: boolean }
function Shell() {
  const app = useApp()
  const { sessions: s, assistant, files } = app
  const tabs: Tab[] = s.tabs,
    editors: EditorTab[] = assistant.editors
  const editor = assistant.editorId
  const active: Tab | undefined = tabs.find((tab) => tab.id === s.tab)
  const home = !editor && s.home
  const [page, setPage] = useState('hosts')
  const [createHost, create] = useState(false)
  const [picker, pick] = useState<PickerTarget | null>(null)
  const [closing, setClosing] = useState<Close | null>(null)
  const [renaming, rename] = useState<Tab | null>(null)
  const [name, setName] = useState('')
  const strip = useRef<HTMLDivElement>(null)
  const [hoverId, hover] = useState<string>()
  const hoverTimer = useRef<number | undefined>(undefined)
  const preview = tabs.find((tab) => tab.id === hoverId && tab.id !== s.tab)
  useEffect(() => {
    const reset = () => {
      clearTimeout(hoverTimer.current)
      hover(undefined)
    }
    window.addEventListener('dragend', reset)
    window.addEventListener('drop', reset)
    return () => {
      clearTimeout(hoverTimer.current)
      window.removeEventListener('dragend', reset)
      window.removeEventListener('drop', reset)
    }
  }, [])
  function title(tab: Tab) {
    return (
      tab.name ||
      (tab.panes.length > 1 ? t('工作区 ', 'Workspace ') + tab.number : s.items[tab.focused]?.label)
    )
  }
  function close(id: string, tab = false) {
    const workspace = tabs.find((e) => e.id === id)
    const ids = tab ? (workspace?.panes ?? []) : [id]
    if (ids.some((k) => ['connected', 'connecting'].includes(s.items[k]?.status))) {
      setClosing({ id, tab, name: workspace ? title(workspace) : s.items[id]?.label })
    } else void call(tab ? 'sessions.closeTab' : 'sessions.close', { id })
  }
  function switchTo(index: number) {
    if (index === 0) void call('sessions.home')
    else if (index <= tabs.length) void call('sessions.tab', { id: tabs[index - 1].id })
    else if (editors[index - tabs.length - 1])
      void call('assistant.editorActivate', { id: editors[index - tabs.length - 1].id })
  }
  useEffect(() => {
    strip.current
      ?.querySelector('[aria-selected=true]')
      ?.scrollIntoView({ inline: 'nearest', block: 'nearest' })
  }, [s.tab, home, editor])
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (e.isComposing || document.querySelector('[role=dialog],[role=listbox]')) return
      const mac = app.platform === 'macos',
        mod = mac ? e.metaKey : e.ctrlKey
      const key = e.key.toLowerCase()
      if (mod && /^[1-9]$/.test(key)) switchTo(key === '9' ? tabs.length + editors.length : Number(key) - 1)
      else if (mod && key === 'w') {
        if (editor) void call('assistant.editorClose', { id: editor })
        else if (!home && s.active) close(s.active)
      } else if (mod && key === 't') pick({})
      else if (mod && key === 'l' && e.shiftKey && app.settings.hasPassword) void call('settings.lock')
      else if (!home && !editor && active) {
        if (mod && ((mac && key === 'd') || (!mac && e.shiftKey && (key === 'd' || key === 'e')))) {
          pick({ id: s.active, side: (mac ? e.shiftKey : key === 'e') ? 'bottom' : 'right' })
        } else if (e.altKey && (!mac || mod) && key.startsWith('arrow')) {
          void call('sessions.neighbour', { direction: key.slice(5) })
        } else if (mod && e.shiftKey && key === 'enter') void call('sessions.zoom', { id: s.active })
        else return
      } else return
      e.preventDefault()
      e.stopPropagation()
    }
    window.addEventListener('keydown', key, true)
    return () => window.removeEventListener('keydown', key, true)
  })
  function drop(e: React.DragEvent, index: number) {
    e.preventDefault()
    const id = e.dataTransfer.getData('uessh-tab')
    const pane = e.dataTransfer.getData('uessh-pane')
    if (id) void call('sessions.move', { id, index })
    else if (pane) void call('sessions.detach', { id: pane, index })
  }
  return (
    <>
      <Frame>
        <button className="home-tab" aria-selected={home} onClick={() => switchTo(0)}>
          <LayoutGrid size={16} />
          {t('工作台', 'Workbench')}
        </button>
        <div
          ref={strip}
          role="tablist"
          className="tab-strip"
          onWheel={(e) => {
            e.currentTarget.scrollLeft += e.deltaY
          }}
        >
          {tabs.map((tab, i) => {
            const session: Session = s.items[tab.focused]
            return (
              <div
                className="desk-tab"
                key={tab.id}
                draggable
                role="tab"
                tabIndex={0}
                aria-selected={!s.home && !editor && s.tab === tab.id}
                title={session.onion ? session.route : session.target}
                onClick={() => {
                  if (!s.home && !editor && s.tab === tab.id && tab.panes.length > 1) {
                    rename(tab)
                    setName(title(tab))
                  } else switchTo(i + 1)
                }}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') switchTo(i + 1)
                }}
                onDragEnter={(e) => {
                  if (!e.dataTransfer.types.includes('uessh-pane')) return
                  clearTimeout(hoverTimer.current)
                  hoverTimer.current = window.setTimeout(() => hover(tab.id), 500)
                }}
                onDragLeave={(e) => {
                  if (!e.currentTarget.contains(e.relatedTarget as Node)) clearTimeout(hoverTimer.current)
                }}
                onAuxClick={(e) => {
                  if (e.button === 1) close(tab.id, true)
                }}
                onDragStart={(e) => e.dataTransfer.setData('uessh-tab', tab.id)}
                onDragOver={(e) => e.preventDefault()}
                onDrop={(e) => {
                  const rect = e.currentTarget.getBoundingClientRect()
                  drop(e, i + Number(e.clientX > rect.left + rect.width / 2))
                }}
              >
                {tab.panes.length > 1 ? (
                  <LayoutGrid size={14} />
                ) : session.onion ? (
                  <Layers size={14} />
                ) : (
                  <i className={'conn ' + session.status} />
                )}
                <span>{title(tab)}</span>
                <button
                  aria-label={t('关闭标签', 'Close tab')}
                  onClick={(e) => {
                    e.stopPropagation()
                    close(tab.id, true)
                  }}
                >
                  <X size={13} />
                </button>
              </div>
            )
          })}
          {editors.map((item, i) => (
            <div
              key={item.id}
              role="tab"
              tabIndex={0}
              aria-selected={editor === item.id}
              className="desk-tab editor"
              onClick={() => switchTo(tabs.length + i + 1)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') switchTo(tabs.length + i + 1)
              }}
            >
              <CodeXml size={15} />
              <span>
                {item.title}
                {item.dirty ? ' •' : ''}
              </span>
              <button
                aria-label={t('关闭编辑器', 'Close editor')}
                onClick={(e) => {
                  e.stopPropagation()
                  void call('assistant.editorClose', { id: item.id })
                }}
              >
                <X size={13} />
              </button>
            </div>
          ))}
        </div>
        <Button
          className="icon"
          variant="ghost"
          title={t('新建终端', 'New terminal')}
          onClick={() => pick({})}
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => drop(e, tabs.length)}
        >
          <Plus size={17} />
        </Button>
      </Frame>
      <main className={preview ? 'previewing' : undefined}>
        <div className="home" hidden={!home}>
          <Navigation page={page} select={setPage} />
          <div className="home-body">
            {page === 'settings' ? (
              <Settings />
            ) : page === 'snippets' ? (
              <Snippets />
            ) : (
              <Workbench page={page} createHost={home && createHost} handled={() => create(false)} />
            )}
          </div>
        </div>
        {!s.home && !editor && active && <Workspace tab={active} pick={pick} close={(id) => close(id)} />}
        {preview && (
          <div className="tab-preview">
            <Workspace tab={preview} pick={pick} close={(id) => close(id)} preview />
          </div>
        )}
        {editor && <SnippetEditor id={editor} />}
      </main>
      {picker && (
        <Picker
          target={picker}
          close={() => pick(null)}
          create={() => {
            pick(null)
            create(true)
            setPage('hosts')
            switchTo(0)
          }}
        />
      )}
      {closing && (
        <Dialog
          title={t('关闭连接', 'Close connection')}
          onClose={() => setClosing(null)}
          footer={
            <>
              <Button onClick={() => setClosing(null)}>{t('取消', 'Cancel')}</Button>
              <Button
                variant="danger"
                onClick={() => {
                  void call(closing.tab ? 'sessions.closeTab' : 'sessions.close', { id: closing.id })
                  setClosing(null)
                }}
              >
                {t('断开并关闭', 'Disconnect and close')}
              </Button>
            </>
          }
        >
          {closing.name} ·{' '}
          {t('关闭后，此处的终端连接将断开。', 'Closing will disconnect the terminal sessions here.')}
        </Dialog>
      )}
      {renaming && (
        <Dialog
          title={t('重命名工作区', 'Rename workspace')}
          onClose={() => rename(null)}
          footer={
            <Button
              variant="primary"
              onClick={() => {
                void call('sessions.rename', { id: renaming.id, name })
                rename(null)
              }}
            >
              {t('保存', 'Save')}
            </Button>
          }
        >
          <Input autoFocus value={name} onChange={(e) => setName(e.target.value)} />
        </Dialog>
      )}
      {files.jobs?.length > 0 && (
        <div className="jobs">
          {files.jobs.map((job: Message) => (
            <div className="card" key={job.id}>
              <Progress
                value={job.progress * 100}
                label={job.current || t('文件传输', 'File transfer')}
                showValue
              />
              {job.error && <p className="error">{job.error}</p>}
            </div>
          ))}
        </div>
      )}
      <UpdateDialog />
      {app.prompt && <Prompt key={app.prompt.id} prompt={app.prompt} />}
    </>
  )
}

function Desktop() {
  const app = useApp()
  const { toast, dismiss } = useToastStack()
  useEffect(() => {
    const failed = (e: PromiseRejectionEvent) => {
      e.preventDefault()
      if (!app.locked)
        toast({
          type: 'error',
          title: t('操作失败', 'Action failed'),
          description: String(e.reason?.message ?? e.reason),
        })
    }
    window.addEventListener('unhandledrejection', failed)
    if (app.locked) dismiss()
    return () => window.removeEventListener('unhandledrejection', failed)
  }, [app.locked, toast, dismiss])
  if (!app.ready) return null
  if (app.locked)
    return (
      <>
        <Frame />
        <LockScreen />
      </>
    )
  return (
    <>
      <Shell />
      <ToastStack />
    </>
  )
}

createRoot(document.getElementById('root')!).render(
  <MotionConfig reducedMotion="user">
    <ToastStackProvider>
      <Desktop />
    </ToastStackProvider>
  </MotionConfig>,
)
