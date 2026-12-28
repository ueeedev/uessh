import {
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type MouseEvent,
  type DragEvent,
  type ReactNode,
} from 'react'
import { createPortal } from 'react-dom'
import {
  ArrowDown,
  ArrowUp,
  ArrowUpRight,
  ChevronLeft,
  ChevronRight,
  CircleAlert,
  Columns3,
  Copy,
  Crosshair,
  Download,
  Eye,
  EyeOff,
  FileArchive,
  FileAudio,
  FileCode2,
  FileImage,
  FileText,
  FileVideo,
  File as FileIcon,
  Folder,
  FolderOpen,
  FolderPlus,
  GalleryHorizontal,
  Grid2X2,
  List,
  LoaderCircle,
  RefreshCw,
  SquareTerminal,
  Terminal,
  Upload,
  X,
  type LucideIcon,
} from 'lucide-react'
import { call, receive, t, useApp } from './bridge'
import { Button, Dialog, Field, Input, Tabs, TabsList, TabsTrigger } from './ui'
import './files.css'

type Sort = 'name' | 'modified' | 'size' | 'kind'
type View = 'icons' | 'list' | 'columns' | 'gallery'
type Item = {
  name: string
  path: string
  dir: boolean
  link: boolean
  size?: number
  modified?: number
  mode?: number
  ext: string
}
type BrowserState = {
  id: string
  local: boolean
  connected: boolean
  path?: string
  error?: string
  selected?: string
  follow: boolean
  busy: boolean
  back: boolean
  forward: boolean
  sort: Sort
  ascending: boolean
  revision: number
}
type Listing = { entries: Item[]; error?: string }
type Menu = { x: number; y: number; path: string; item?: Item }
const chunkSize = 192 * 1024

type DropHit = { id: string; terminal: boolean; path?: string }
declare global {
  interface Window {
    uesshDropTarget: (phase: 'move' | 'leave' | 'drop', x: number, y: number) => DropHit | null
  }
}

// Some hosts deliver the same drag to both AppKit and the web view. Pair
// opposite deliveries only, so two consecutive Finder drops still work.
let previousDrop: { target: string; native: boolean; at: number } | undefined
function claimDrop({ id, terminal, path }: DropHit, native: boolean) {
  const target = JSON.stringify([id, terminal, path])
  const at = performance.now()
  if (previousDrop?.target === target && previousDrop.native !== native && at - previousDrop.at < 1000) {
    previousDrop = undefined
    return false
  }
  previousDrop = { target, native, at }
  return true
}

const hint = document.createElement('div')
hint.className = 'drop-region files'
const warning = document.createElement('div')
warning.className = 'fs-drop'
warning.setAttribute('role', 'alert')
let hideWarning: number | undefined
receive((message) => {
  if (
    message.type === 'state' &&
    (message.state.locked || message.state.prompt || message.state.sessions?.home)
  ) {
    hint.remove()
    warning.remove()
    if (message.state.locked) previousDrop = undefined
  }
  if (message.type === 'drop-error') {
    warning.textContent = t(
      '无法上传拖入的文件，请检查目标目录和连接。',
      'Could not upload the dropped files. Check the destination and connection.',
    )
    document.body.append(warning)
    window.clearTimeout(hideWarning)
    hideWarning = window.setTimeout(() => warning.remove(), 4500)
  }
})

// The Flutter surface and the DOM can have different pixel ratios. Only
// return the destination under the pointer, never a local source path.
window.uesshDropTarget = (phase, x, y) => {
  hint.remove()
  if (phase === 'leave' || document.querySelector('[role=dialog]')) return null
  const hit = document.elementFromPoint(x * window.innerWidth, y * window.innerHeight)
  const area = hit?.closest<HTMLElement>('.fs-body[data-file-session], .pane[data-session]')
  const id = area?.dataset.session || area?.dataset.fileSession
  if (!area || !id) return null
  const terminal = area.classList.contains('pane')
  if (terminal && area.querySelector('.retry')) return null
  const folder = hit?.closest<HTMLElement>('[data-folder]')
  const path = folder?.dataset.folder || area.dataset.current
  if (!terminal && (!path || (area.dataset.drives && path === '/'))) return null
  if (phase === 'move') {
    const rect = (folder || area).getBoundingClientRect()
    hint.textContent = terminal ? t('松开上传到终端目录', 'Drop in terminal directory') : path!
    Object.assign(hint.style, {
      position: 'fixed',
      top: rect.top + 'px',
      left: rect.left + 'px',
      width: rect.width + 'px',
      height: rect.height + 'px',
      overflow: 'hidden',
    })
    document.body.append(hint)
    return null
  }
  const destination = terminal ? { id, terminal } : { id, terminal, path }
  return claimDrop(destination, true) ? destination : null
}

function asBase64(blob: Blob) {
  return new Promise<string>((resolve, reject) => {
    const reader = new FileReader()
    reader.onerror = () => reject(reader.error)
    reader.onload = () => resolve(String(reader.result).split(',')[1] || '')
    reader.readAsDataURL(blob)
  })
}

/** Read handles synchronously while the drop still has access to local files.
 * Stage one bounded chunk at a time, including empty files and directories. */
export async function dropFiles(id: string, transfer: DataTransfer, terminal: boolean, path?: string) {
  const handles = Array.from(transfer.items || [])
    .filter((i) => i.kind === 'file')
    .map((i) => i.webkitGetAsEntry?.() ?? i.getAsFile())
    .filter((i) => i != null)
  const files = handles.length ? handles : Array.from(transfer.files)
  if (!files.length) return
  // Capture FileSystemEntries above while the event is live. Prefer the
  // native path/bookmark if the same gesture reaches desktop_drop as well.
  await new Promise((resolve) => window.setTimeout(resolve, 90))
  if (!claimDrop({ id, terminal, path }, false)) return
  const key = await call<string | null>('files.dropStart', { id, terminal, path })
  if (!key) return
  async function stage(entry: File | FileSystemEntry, prefix: string) {
    const name = prefix + entry.name
    if (!(entry instanceof File) && entry.isDirectory) {
      await call('files.dropChunk', { id, key, name, directory: true })
      const reader = (entry as FileSystemDirectoryEntry).createReader()
      // Chromium returns at most 100 children in a batch.
      while (true) {
        const items = await new Promise<FileSystemEntry[]>((resolve, reject) =>
          reader.readEntries(resolve, reject),
        )
        if (!items.length) return
        for (const child of items) await stage(child, name + '/')
      }
    }
    const file =
      entry instanceof File
        ? entry
        : await new Promise<File>((resolve, reject) => (entry as FileSystemFileEntry).file(resolve, reject))
    let offset = 0
    do {
      const data = await asBase64(file.slice(offset, offset + chunkSize))
      await call('files.dropChunk', { id, key, name, data, append: offset > 0 })
      offset += chunkSize
    } while (offset < file.size)
  }
  try {
    for (const file of files) await stage(file, '')
  } catch (e) {
    await call('files.dropEnd', { id, key, cancel: true }).catch(() => {})
    throw e
  }
  await call('files.dropEnd', { id, key })
}

const kindMap = new Map<string, string>()
for (const [kind, extensions] of Object.entries({
  image: 'png jpg jpeg gif webp bmp svg ico heic tif tiff avif',
  code: 'dart js ts jsx tsx py go rs c h cc cpp hpp java kt rb php sh bash zsh fish swift lua pl sql html htm css scss vue json yaml yml toml xml ini conf cfg env service socket timer properties gradle mk cmake tf nginx',
  text: 'txt md log csv tsv rst out err',
  archive: 'zip tar gz tgz bz2 xz 7z rar zst deb rpm jar war iso',
  video: 'mp4 mkv mov avi webm flv m4v',
  audio: 'mp3 wav flac ogg m4a aac opus',
  pdf: 'pdf',
  document: 'doc docx xls xlsx ppt pptx odt rtf',
}))
  for (const ext of extensions.split(' ')) kindMap.set(ext, kind)
const textFiles = new Set(
  'dockerfile makefile readme license hosts fstab passwd group crontab authorized_keys known_hosts config profile bashrc .bashrc .profile .zshrc .vimrc .gitconfig .gitignore .env'.split(
    ' ',
  ),
)
function kind(e: Item) {
  if (e.dir) return 'folder'
  return (
    kindMap.get(e.ext) ||
    (textFiles.has(e.name.toLowerCase()) ? 'text' : e.mode && e.mode & 0x49 ? 'executable' : 'file')
  )
}
function category(e: Item) {
  const labels: Record<string, string> = {
    folder: t('文件夹', 'Folder'),
    text: t('文本', 'Text'),
    code: t('代码', 'Code'),
    archive: t('压缩包', 'Archive'),
    image: t('图片', 'Image'),
    video: t('视频', 'Video'),
    audio: t('音频', 'Audio'),
    pdf: 'PDF',
    document: t('文档', 'Document'),
    executable: t('可执行文件', 'Executable'),
    file: t('文件', 'File'),
  }
  return labels[kind(e)] + (e.link ? t(' (链接)', ' (link)') : '')
}
const icons: Record<string, LucideIcon> = {
  folder: Folder,
  text: FileText,
  image: FileImage,
  code: FileCode2,
  archive: FileArchive,
  video: FileVideo,
  audio: FileAudio,
  pdf: FileText,
  document: FileText,
  executable: SquareTerminal,
  file: FileIcon,
}
function Glyph({ entry, size = 16 }: { entry: Item; size?: number }) {
  const type = kind(entry)
  const Icon = icons[type] || FileIcon
  return (
    <span className={'fs-glyph fs-' + type}>
      <Icon size={size} strokeWidth={size > 20 ? 1.45 : 1.65} />
      {entry.link && <ArrowUpRight className="fs-link" size={Math.max(11, size / 3)} />}
    </span>
  )
}
function sizeText(num?: number) {
  if (num == null) return '—'
  if (num < 1024) return num + ' B'
  const exp = Math.min(4, Math.floor(Math.log2(num) / 10))
  return (num / 1024 ** exp).toFixed(1) + ' ' + ['B', 'KB', 'MB', 'GB', 'TB'][exp]
}
function modified(time?: number) {
  return time == null
    ? '—'
    : new Date(time).toLocaleString(t('zh-CN', 'en-GB'), {
        year: 'numeric',
        month: '2-digit',
        day: '2-digit',
        hour: '2-digit',
        minute: '2-digit',
      })
}
function permissions(mode?: number) {
  if (mode == null) return '—'
  return (
    Array.from('rwxrwxrwx', (ch, i) => (mode & (1 << (8 - i)) ? ch : '-')).join('') +
    ' · ' +
    (mode & 0o777).toString(8)
  )
}
function parents(path: string) {
  const dirs = ['/']
  for (const segment of path.split('/').filter(Boolean))
    dirs.push((dirs[dirs.length - 1] === '/' ? '' : dirs[dirs.length - 1]) + '/' + segment)
  return dirs
}
function sortList(list: Item[], state: BrowserState, hidden: boolean) {
  const rows = list.filter((e) => hidden || !e.name.startsWith('.'))
  const names = new Intl.Collator(t('zh', 'en'), { sensitivity: 'base', numeric: true })
  return rows.sort((a, b) => {
    if (a.dir !== b.dir) return a.dir ? -1 : 1
    let diff = 0
    if (state.sort === 'modified' || state.sort === 'size') diff = (a[state.sort] || 0) - (b[state.sort] || 0)
    if (state.sort === 'kind') diff = names.compare(category(a), category(b))
    return (diff || names.compare(a.name, b.name)) * (state.ascending === false ? -1 : 1)
  })
}

const imageTypes: Record<string, string> = {
  png: 'png',
  jpg: 'jpeg',
  jpeg: 'jpeg',
  gif: 'gif',
  webp: 'webp',
  bmp: 'bmp',
  ico: 'x-icon',
  heic: 'heic',
  tif: 'tiff',
  tiff: 'tiff',
  avif: 'avif',
}
function Preview({ id, entry, revision }: { id: string; entry: Item; revision: number }) {
  const [content, setContent] = useState<ReactNode>(null)
  useEffect(() => {
    let live = true
    const type = kind(entry)
    const size = entry.size || 0
    const image = type === 'image' && !!imageTypes[entry.ext] && size > 0 && size <= 8 * 1024 * 1024
    const text = type === 'text' || type === 'code' || (type === 'file' && size <= 256 * 1024)
    const fallback = <Glyph entry={entry} size={54} />
    if (!image && !text) {
      setContent(fallback)
      return
    }
    setContent(<LoaderCircle className="fs-spinner" size={19} />)
    call<string>('files.preview', { id, path: entry.path, image })
      .then((raw) => {
        if (!live) return
        if (image) {
          setContent(
            <img
              draggable={false}
              alt={entry.name}
              src={'data:image/' + imageTypes[entry.ext] + ';base64,' + raw}
              onError={() => {
                if (live) setContent(fallback)
              }}
            />,
          )
        } else {
          const bytes = Uint8Array.from(atob(raw), (v) => v.charCodeAt(0))
          // Untrusted files are always rendered as text, even HTML and scripts.
          setContent(
            bytes.includes(0) ? fallback : <pre>{new TextDecoder().decode(bytes.subarray(0, 65536))}</pre>,
          )
        }
      })
      .catch(() => {
        if (live) setContent(fallback)
      })
    return () => {
      live = false
    }
  }, [id, entry.path, entry.size, entry.modified, revision])
  return (
    <div className="fs-preview">
      <div className="fs-content">{content}</div>
      <aside>
        <strong>{entry.name}</strong>
        <div>{category(entry)}</div>
        {!entry.dir && <div>{sizeText(entry.size)}</div>}
        <div>{modified(entry.modified)}</div>
        <code>{permissions(entry.mode)}</code>
        {entry.size && entry.size > 65536 && (kind(entry) === 'text' || kind(entry) === 'code') ? (
          <div>{t('仅预览前 64 KB', 'Showing the first 64 KB')}</div>
        ) : null}
      </aside>
    </div>
  )
}

function Tool({
  icon: Icon,
  label,
  click,
  disabled,
  pressed,
  loading,
}: {
  icon: LucideIcon
  label: string
  click: () => void
  disabled?: boolean
  pressed?: boolean
  loading?: boolean
}) {
  return (
    <Button
      className="icon fs-tool"
      variant="ghost"
      title={label}
      aria-pressed={pressed}
      disabled={disabled}
      onClick={click}
    >
      <Icon size={15} className={loading ? 'fs-spinner' : undefined} />
    </Button>
  )
}

function Popup({
  menu,
  close,
  actions,
}: {
  menu: Menu
  close: () => void
  actions: [LucideIcon, string, () => void][]
}) {
  const ref = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => {
    const el = ref.current!
    el.style.left = Math.max(6, Math.min(menu.x, window.innerWidth - el.offsetWidth - 6)) + 'px'
    el.style.top = Math.max(6, Math.min(menu.y, window.innerHeight - el.offsetHeight - 6)) + 'px'
    el.focus()
  }, [menu])
  useEffect(() => {
    const dismiss = (e: PointerEvent) => {
      if (!ref.current?.contains(e.target as Node)) close()
    }
    window.addEventListener('pointerdown', dismiss, true)
    window.addEventListener('blur', close)
    return () => {
      window.removeEventListener('pointerdown', dismiss, true)
      window.removeEventListener('blur', close)
    }
  }, [close])
  return createPortal(
    <div
      role="menu"
      className="fs-menu"
      ref={ref}
      tabIndex={-1}
      onBlur={(e) => {
        if (e.relatedTarget instanceof Node && !e.currentTarget.contains(e.relatedTarget)) close()
      }}
      onContextMenu={(e) => e.preventDefault()}
      onKeyDown={(e) => {
        if (e.key === 'Escape') close()
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
          e.preventDefault()
          const buttons = Array.from(e.currentTarget.querySelectorAll('button'))
          const index = buttons.indexOf(document.activeElement as HTMLButtonElement)
          buttons[(index + buttons.length + (e.key === 'ArrowDown' ? 1 : -1)) % buttons.length]?.focus()
        }
      }}
    >
      {actions.map(([Icon, label, fn]) => (
        <Button
          key={label}
          variant="ghost"
          role="menuitem"
          onClick={() => {
            close()
            fn()
          }}
        >
          <Icon size={14} />
          {label}
        </Button>
      ))}
    </div>,
    document.body,
  )
}

const views: [View, LucideIcon, string, string][] = [
  ['icons', Grid2X2, '图标', 'Icons'],
  ['list', List, '列表', 'List'],
  ['columns', Columns3, '分栏', 'Columns'],
  ['gallery', GalleryHorizontal, '画廊', 'Gallery'],
]

export function Files({ id }: { id: string }) {
  // Reset transient dialogs and listings as a unit on a pane switch. The
  // provider retains each pane's path, history, sorting and selection.
  return <Browser key={id} id={id} />
}

function Browser({ id }: { id: string }) {
  const app = useApp()
  const state = app.files as BrowserState
  const hidden = !!app.settings.showHiddenFiles
  const mode: View = app.settings.fileViewMode || 'list'
  const connected = state.id === id && state.connected
  const connectedAt = app.sessions.items[id]?.connectedAt
  const current = connected ? state.path : undefined
  const folders = useMemo(() => (current ? parents(current) : []), [current])
  const [listings, setListings] = useState<Map<string, Listing>>(new Map())
  const [menu, setMenu] = useState<Menu>()
  const [preview, setPreview] = useState<Item>()
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const [downloads, setDownloads] = useState(0)
  const [drop, setDrop] = useState('')
  const [mkdir, setMkdir] = useState<string>()
  const [name, setName] = useState('')
  const [mkdirError, setMkdirError] = useState('')
  const [adding, setAdding] = useState(false)
  const columns = useRef<HTMLDivElement>(null)
  const crumbs = useRef<HTMLDivElement>(null)
  const driveRoot = (path: string) => state.local && app.platform === 'windows' && path === '/'
  const rows = useMemo(() => {
    const sorted = new Map<string, Item[]>()
    for (const [p, l] of listings) sorted.set(p, sortList(l.entries, state, hidden))
    return sorted
  }, [listings, state.sort, state.ascending, hidden, app.locale])
  const list = current ? rows.get(current) : undefined
  const selected = list?.find((e) => e.path === state.selected)
  const gallery = selected || list?.[0]

  useEffect(() => {
    if (!connected) return
    call('files.start', { id }).catch((e) => setError(String(e)))
  }, [id, connected, connectedAt])
  useEffect(() => {
    if (!current || state.busy || state.error) return
    let live = true
    const dirs = mode === 'columns' ? folders : [current]
    Promise.all(
      dirs.map(async (dir) => {
        try {
          const entries = await call<Item[]>('files.list', { id, path: dir })
          return [dir, { entries: entries || [] }] as const
        } catch (e) {
          return [dir, { entries: [] as Item[], error: String(e) }] as const
        }
      }),
    ).then((results) => {
      if (live) setListings(new Map<string, Listing>(results))
    })
    return () => {
      live = false
    }
  }, [id, current, state.busy, state.error, state.revision, folders, mode])
  useLayoutEffect(() => {
    if (crumbs.current) crumbs.current.scrollLeft = crumbs.current.scrollWidth
  }, [current])
  useLayoutEffect(() => {
    if (columns.current) columns.current.scrollLeft = columns.current.scrollWidth
  }, [current, state.selected, mode, !!selected])
  useEffect(() => {
    setMenu(undefined)
    setPreview(undefined)
    setError('')
  }, [current])
  useEffect(() => {
    if (!notice) return
    const timer = setTimeout(() => setNotice(''), 3000)
    return () => clearTimeout(timer)
  }, [notice])
  function run(op: string, args: Record<string, unknown> = {}) {
    setError('')
    call('files.' + op, { id, ...args }).catch((e) => setError(String(e)))
  }
  function setting(key: string, value: string | boolean) {
    call('settings.set', { key, value }).catch((e) => setError(String(e)))
  }
  function open(item: Item) {
    if (item.dir) run('go', { path: item.path })
    else setPreview(item)
  }
  async function download(path: string) {
    setError('')
    setNotice('')
    setDownloads((count) => count + 1)
    try {
      const ok = await call<boolean>('files.download', { id, path })
      setNotice(ok ? t('下载完成', 'Download complete') : '')
    } catch (e) {
      setNotice('')
      setError(String(e))
    } finally {
      setDownloads((count) => count - 1)
    }
  }
  async function makeFolder() {
    if (!mkdir || !name.trim() || adding) return
    setAdding(true)
    try {
      await call('files.mkdir', { id, path: mkdir, name: name.trim() })
      setMkdir(undefined)
    } catch (e) {
      setMkdirError(String(e))
    } finally {
      setAdding(false)
    }
  }
  function popup(e: MouseEvent, path: string, item?: Item) {
    e.preventDefault()
    e.stopPropagation()
    if (item) run('select', { value: item.path })
    setMenu({ x: e.clientX, y: e.clientY, path, item })
  }
  function actions({ path, item }: Menu) {
    const options: [LucideIcon, string, () => void][] = []
    if (item) options.push([FolderOpen, t('打开', 'Open'), () => open(item)])
    if ((!item || item.dir) && !driveRoot(path)) {
      options.push(
        [Terminal, t('在终端中进入', 'Go here in terminal'), () => run('cd', { path })],
        [SquareTerminal, t('在此位置新建窗口', 'Open in new tab'), () => run('openHere', { path })],
        [Upload, t('上传文件到这里…', 'Upload here…'), () => run('upload', { path })],
        [
          FolderPlus,
          t('新建文件夹', 'New folder'),
          () => {
            setName('')
            setMkdirError('')
            setMkdir(path)
          },
        ],
      )
    }
    options.push([
      Copy,
      t('复制路径', 'Copy path'),
      () => {
        call('workbench.copy', { text: path })
          .then(() => setNotice(t('路径已复制', 'Path copied')))
          .catch((e) => setError(String(e)))
      },
    ])
    if (!item) options.push([RefreshCw, t('刷新', 'Refresh'), () => run('refresh')])
    if (item && !item.dir) options.push([Download, t('下载…', 'Download…'), () => download(path)])
    return options
  }
  function target(e: DragEvent) {
    return (e.target as Element).closest<HTMLElement>('[data-folder]')?.dataset.folder || current
  }
  function item(e: Item, view: View, isSelected: boolean) {
    const tile = view === 'icons' || view === 'gallery'
    return (
      <button
        key={e.path}
        className="fs-item"
        type="button"
        aria-pressed={isSelected}
        data-folder={e.dir ? e.path : undefined}
        data-drop={drop === e.path || undefined}
        title={e.name}
        onClick={(ev) => {
          ev.stopPropagation()
          if (!ev.detail || (view === 'columns' && e.dir)) open(e)
          else run('select', { value: e.path })
        }}
        onDoubleClick={() => {
          if (view !== 'columns' || !e.dir) open(e)
        }}
        onContextMenu={(ev) => popup(ev, e.path, e)}
      >
        <Glyph entry={e} size={tile ? 32 : 16} />
        <span className="fs-name">{e.name}</span>
        {view === 'columns' && e.dir && <ChevronRight size={13} />}
        {view === 'list' && (
          <>
            <span>{modified(e.modified)}</span>
            <span>{e.dir ? '—' : sizeText(e.size)}</span>
            <span>{category(e)}</span>
          </>
        )}
      </button>
    )
  }
  const headers: [Sort, string][] = [
    ['name', t('名称', 'Name')],
    ['modified', t('修改时间', 'Modified')],
    ['size', t('大小', 'Size')],
    ['kind', t('类型', 'Kind')],
  ]
  const pending = (
    <div className="fs-message">
      <LoaderCircle className="fs-spinner" size={16} />
      {t('读取中…', 'Loading…')}
    </div>
  )
  const empty = (
    <div className="fs-message">
      <FolderOpen size={18} />
      {t('空文件夹', 'Empty folder')}
    </div>
  )
  const failed = state.error || (current && listings.get(current)?.error)
  function body() {
    if (!connected)
      return <div className="fs-message">{t('连接后才能浏览文件', 'Connect to browse files')}</div>
    if (failed)
      return (
        <div className="fs-message">
          <CircleAlert size={17} />
          {failed}
          <Button onClick={() => run(current ? 'refresh' : 'locate')}>{t('重试', 'Retry')}</Button>
        </div>
      )
    if (!current || !list) return pending
    if (mode === 'columns')
      return (
        <div className="fs-columns" ref={columns}>
          {folders.map((dir, i) => (
            <div className="fs-column" key={dir} data-folder={dir} onContextMenu={(e) => popup(e, dir)}>
              {listings.get(dir)?.error ||
                (!rows.has(dir)
                  ? pending
                  : !rows.get(dir)?.length
                    ? empty
                    : rows
                        .get(dir)
                        ?.map((e) => item(e, 'columns', e.path === (folders[i + 1] || state.selected))))}
            </div>
          ))}
          {selected && !selected.dir && (
            <Preview key={selected.path} id={id} entry={selected} revision={state.revision} />
          )}
        </div>
      )
    if (!list.length) return empty
    if (mode === 'gallery' && gallery)
      return (
        <div className="fs-gallery">
          <Preview key={gallery.path} id={id} entry={gallery} revision={state.revision} />
          <div className="fs-strip">{list.map((e) => item(e, 'gallery', e.path === gallery.path))}</div>
        </div>
      )
    if (mode === 'icons')
      return <div className="fs-icons">{list.map((e) => item(e, 'icons', e.path === state.selected))}</div>
    return (
      <div className="fs-list">
        <div className="fs-headers">
          {headers.map(([sort, label]) => (
            <button key={sort} onClick={() => run('sort', { value: sort })}>
              {label}
              {sort === state.sort && (state.ascending ? <ArrowUp size={12} /> : <ArrowDown size={12} />)}
            </button>
          ))}
        </div>
        {list.map((e) => item(e, 'list', e.path === state.selected))}
      </div>
    )
  }
  return (
    <div className="fs-browser">
      <div className="fs-toolbar row">
        <Tool
          icon={ChevronLeft}
          label={t('后退', 'Back')}
          disabled={!connected || !state.back}
          click={() => run('back')}
        />
        <Tool
          icon={ChevronRight}
          label={t('前进', 'Forward')}
          disabled={!connected || !state.forward}
          click={() => run('forward')}
        />
        <Tool
          icon={ArrowUp}
          label={t('上一级', 'Up')}
          disabled={!current || current === '/'}
          click={() => run('up')}
        />
        <div className="fs-crumbs" ref={crumbs}>
          {folders.map((path, i) => (
            <span key={path} className="row">
              {i > 0 && <ChevronRight size={12} />}
              <button title={path} onClick={() => run('go', { path })}>
                {path.split('/').pop() || '/'}
              </button>
            </span>
          ))}
        </div>
        {list && <span className="muted fs-count">{t(list.length + ' 项', list.length + ' items')}</span>}
        <Tool
          icon={Crosshair}
          label={t('跟随终端当前目录', 'Follow terminal directory')}
          pressed={!!state.follow}
          click={() => run('follow', { value: !state.follow })}
        />
        <Tool
          icon={hidden ? Eye : EyeOff}
          label={hidden ? t('不显示隐藏文件', 'Hide hidden files') : t('显示隐藏文件', 'Show hidden files')}
          pressed={hidden}
          click={() => setting('showHiddenFiles', !hidden)}
        />
        <Tool
          icon={Upload}
          label={t('上传文件…', 'Upload files…')}
          disabled={!current || driveRoot(current)}
          click={() => run('upload', { path: current })}
        />
        <Tool
          icon={state.busy ? LoaderCircle : RefreshCw}
          loading={state.busy}
          label={t('刷新', 'Refresh')}
          disabled={!connected || state.busy}
          click={() => run(current ? 'refresh' : 'locate')}
        />
        <Tabs value={mode} className="fs-modes" onValueChange={(v) => setting('fileViewMode', v)}>
          <TabsList aria-label={t('文件视图', 'File view')}>
            {views.map(([v, Icon, zh, en]) => (
              <TabsTrigger value={v} key={v} aria-label={t(zh, en)} title={t(zh, en)}>
                <Icon size={15} />
              </TabsTrigger>
            ))}
          </TabsList>
        </Tabs>
        <Tool icon={X} label={t('关闭文件', 'Close files')} click={() => setting('showFilePanel', false)} />
      </div>
      {(error || downloads > 0 || notice) && (
        <div role="status" className={'fs-feedback row' + (error ? ' failed' : '')}>
          {error || (downloads ? t('正在下载…', 'Downloading…') : notice)}
          <div className="spacer" />
          {(error || !downloads) && (
            <Tool
              icon={X}
              label={t('关闭', 'Close')}
              click={() => {
                setError('')
                setNotice('')
              }}
            />
          )}
        </div>
      )}
      <div
        className="fs-body"
        key={current}
        data-drop={!!drop || undefined}
        data-file-session={current ? id : undefined}
        data-current={current}
        data-drives={driveRoot('/') || undefined}
        onClick={(e) => {
          if (state.selected && !(e.target as Element).closest('button, .fs-preview'))
            run('select', { value: null })
        }}
        onContextMenu={(e) => {
          if (current) popup(e, current)
        }}
        onDragOver={(e) => {
          if (!e.dataTransfer.types.includes('Files')) return
          e.preventDefault()
          e.stopPropagation()
          const dir = target(e)
          if (dir && !driveRoot(dir)) {
            e.dataTransfer.dropEffect = 'copy'
            setDrop(dir)
          }
        }}
        onDragLeave={(e) => {
          if (!(e.relatedTarget instanceof Node) || !e.currentTarget.contains(e.relatedTarget)) setDrop('')
        }}
        onDrop={(e) => {
          e.preventDefault()
          e.stopPropagation()
          setDrop('')
          const dir = target(e)
          if (!dir || driveRoot(dir)) return
          setError('')
          dropFiles(id, e.dataTransfer, false, dir).catch((err) => setError(String(err)))
        }}
      >
        {body()}
        {drop && (
          <div className="fs-drop">
            <Upload size={16} />
            {drop}
          </div>
        )}
      </div>
      {menu && <Popup menu={menu} close={() => setMenu(undefined)} actions={actions(menu)} />}
      {preview && (
        <Dialog
          title={preview.name}
          wide
          onClose={() => setPreview(undefined)}
          footer={
            <>
              <Button onClick={() => setPreview(undefined)}>{t('关闭', 'Close')}</Button>
              <Button
                variant="primary"
                onClick={() => {
                  setPreview(undefined)
                  void download(preview.path)
                }}
              >
                <Download size={15} />
                {t('下载…', 'Download…')}
              </Button>
            </>
          }
        >
          <div className="fs-preview-dialog">
            <Preview entry={preview} id={id} revision={state.revision} />
          </div>
        </Dialog>
      )}
      {mkdir && (
        <Dialog
          title={t('新建文件夹', 'New folder')}
          onClose={() => setMkdir(undefined)}
          footer={
            <>
              <Button disabled={adding} onClick={() => setMkdir(undefined)}>
                {t('取消', 'Cancel')}
              </Button>
              <Button variant="primary" disabled={adding || !name.trim()} onClick={makeFolder}>
                {t('创建', 'Create')}
              </Button>
            </>
          }
        >
          <Field label={t('文件夹名称', 'Folder name')}>
            <Input
              autoFocus
              value={name}
              onChange={(e) => setName(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && !e.nativeEvent.isComposing) void makeFolder()
              }}
            />
          </Field>
          {mkdirError && (
            <div className="fs-feedback failed" role="alert">
              {mkdirError}
            </div>
          )}
        </Dialog>
      )}
    </div>
  )
}
