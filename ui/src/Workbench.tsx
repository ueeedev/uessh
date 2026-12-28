import { useEffect, useRef, useState } from 'react'
import {
  ArrowDown,
  ArrowDownLeft,
  ArrowRight,
  ArrowUp,
  ArrowUpRight,
  Briefcase,
  Bug,
  Check,
  ChevronDown,
  ChevronUp,
  CircleAlert,
  CircleStop,
  Cloud,
  Code,
  Copy as CopyIcon,
  Cpu,
  Database,
  Eye,
  EyeOff,
  FileUp,
  FlaskConical,
  Folder,
  FolderPlus,
  Gamepad2,
  Globe,
  HardDrive,
  Heart,
  History,
  House,
  KeyRound,
  Laptop,
  Layers,
  LockKeyhole,
  Monitor,
  Network,
  Pencil,
  Play,
  Plus,
  RefreshCw,
  Rocket,
  Router,
  Search,
  Server,
  Shield,
  Star,
  Terminal,
  Trash2,
  Waypoints,
  X,
  Zap,
  type LucideIcon,
} from 'lucide-react'
import { useApp, call, t } from './bridge'
import { Button, Dialog, Field, Input, Select, Switch } from './ui'
import { AnimatedCounter } from './components/arc/animated-counter/animated-counter'
import { EmptyState } from './components/arc/empty-state/empty-state'
import { Tabs, TabsList, TabsTrigger } from './components/arc/tabs/tabs'
import './workbench.css'

type AvatarSpec = { kind: string; symbol?: string; color?: number }
type Host = {
  id: string
  label: string
  displayName: string
  target: string
  address: string
  username: string
  port: number
  authMethod: string
  icon?: AvatarSpec
  groupId?: string
  keyId?: string
  reach: string
  latency?: number
}
type Group = { id: string; name: string }
type SavedKey = Group & { keyType?: string; publicKey?: string; fingerprint?: string }
type Route = {
  id: string
  displayName: string
  name?: string
  jumpHostIds: string[]
  targetHostId: string
  command: string
  note?: string
  available: boolean
}
type Mode = 'local' | 'remote' | 'dynamic'
type Rule = {
  id: string
  displayName: string
  name: string
  type: Mode
  hostId: string
  bindHost: string
  bindPort: number
  targetHost: string
  targetPort: number
  autoStart: boolean
  note?: string
  address: string
  summary: string
  command: string
  status: 'stopped' | 'starting' | 'running' | 'error'
  boundPort?: number
  connections: number
  totalConnections: number
  up: string
  down: string
  error?: string
}
type State = {
  hosts: Host[]
  groups: Group[]
  keys: SavedKey[]
  routes: Route[]
  forwards: Rule[]
  overview: boolean
  checks: boolean
  lastId?: string
  lastAt?: number
  geo: Record<string, { code: string; place: string }>
  loading: Record<string, boolean>
  errors: Record<string, string | null>
}
type Kind = 'Host' | 'Group' | 'Key' | 'Route' | 'Forward'
type Editing = { kind: Kind; id?: string }
type OpenEditor = (kind: Kind, id?: string) => void
type Invoke = (op: string, id?: string) => void

const symbols: Record<string, LucideIcon> = {
  dns: Server,
  storage: HardDrive,
  cloud: Cloud,
  computer: Monitor,
  laptop: Laptop,
  router: Router,
  lan: Network,
  hub: Waypoints,
  memory: Cpu,
  terminal: Terminal,
  code: Code,
  database: Database,
  public: Globe,
  security: LockKeyhole,
  shield: Shield,
  home: House,
  work: Briefcase,
  rocket: Rocket,
  science: FlaskConical,
  bug: Bug,
  game: Gamepad2,
  bolt: Zap,
  star: Star,
  favorite: Heart,
}
const colors = [
  0xff6750a4, 0xff1e88e5, 0xff00897b, 0xff43a047, 0xfff9a825, 0xfffb8c00, 0xffe53935, 0xffd81b60, 0xff6d4c41,
  0xff546e7a,
]
const colorOf = (n?: number) =>
  n == null ? 'var(--accent)' : '#' + (n & 0xffffff).toString(16).padStart(6, '0')
const forwardTypes = () => ({
  local: t('本地 (-L)', 'Local (-L)'),
  remote: t('远程 (-R)', 'Remote (-R)'),
  dynamic: t('动态 (-D)', 'Dynamic (-D)'),
})
const matched = (query: string, ...parts: Array<string | undefined>) =>
  !query || parts.some((s) => s?.toLowerCase().includes(query))
const active = (r: Rule) => r.status === 'running' || r.status === 'starting'
const errorText = (e: unknown) =>
  (e instanceof Error ? e.message : String(e)).replace(/^(Invalid argument\(s\)|Bad state|Exception): /, '')

function Action({
  label,
  icon: Icon,
  run,
  disabled = false,
}: {
  label: string
  icon: LucideIcon
  run: () => void
  disabled?: boolean
}) {
  return (
    <Button
      type="button"
      variant="ghost"
      className="icon wb-action"
      onClick={run}
      title={label}
      aria-label={label}
      disabled={disabled}
    >
      <Icon size={15} />
    </Button>
  )
}

function Copy({ text, label }: { text: string; label: string }) {
  const [result, setResult] = useState('')
  useEffect(() => {
    if (!result) return
    const id = setTimeout(() => setResult(''), 1800)
    return () => clearTimeout(id)
  }, [result])
  return (
    <Action
      label={result || label}
      icon={!result ? CopyIcon : result === t('已复制', 'Copied') ? Check : CircleAlert}
      run={() =>
        call('workbench.copy', { text })
          .then(() => setResult(t('已复制', 'Copied')))
          .catch((e) => setResult(errorText(e)))
      }
    />
  )
}

function Choices({
  value,
  labels,
  change,
  name,
}: {
  value: string
  labels: Record<string, string>
  change: (v: string) => void
  name: string
}) {
  return (
    <Tabs className="wb-tabs" value={value} onValueChange={change}>
      <TabsList aria-label={name}>
        {Object.entries(labels).map(([v, label]) => (
          <TabsTrigger key={v} value={v}>
            {label}
          </TabsTrigger>
        ))}
      </TabsList>
    </Tabs>
  )
}

function SearchBox({ value, change, label }: { value: string; change: (v: string) => void; label: string }) {
  return (
    <div className="wb-search">
      <Search size={15} />
      <Input
        aria-label={label}
        value={value}
        placeholder={label}
        autoComplete="off"
        onChange={(e) => change(e.target.value)}
      />
      {value && <Action icon={X} label={t('清空', 'Clear')} run={() => change('')} />}
    </div>
  )
}

// Only country artwork is shared by avatars. Never place externally supplied
// SVG in the DOM as markup.
const flags = new Map<string, Promise<string | null>>()
function Avatar({
  data,
  host,
}: {
  data: State
  host: { displayName: string; icon?: AvatarSpec; address: string }
}) {
  const { icon } = host
  const geo = icon?.kind === 'flag' ? data.geo[host.address.trim().toLowerCase()] : undefined
  const code = geo?.code
  const [image, setImage] = useState<{ code: string; src: string }>()
  useEffect(() => {
    if (!code) return
    let live = true
    if (!flags.has(code)) flags.set(code, call<string | null>('workbench.flag', { code }))
    flags
      .get(code)
      ?.then((src) => {
        if (live && src) setImage({ code, src })
        if (!src) flags.delete(code)
      })
      .catch(() => flags.delete(code))
    return () => {
      live = false
    }
  }, [code])
  const Icon = icon?.kind === 'icon' && icon.symbol ? symbols[icon.symbol] : undefined
  const color = colorOf(icon?.color)
  return (
    <span
      className="wb-avatar"
      title={geo?.place}
      style={{
        color: 'color-mix(in srgb, ' + color + ' 78%, var(--fg))',
        background: 'color-mix(in srgb, ' + color + ' 12%, var(--panel))',
      }}
    >
      {image && image.code === code ? (
        <img src={image.src} alt={geo?.place} />
      ) : Icon ? (
        <Icon size={18} />
      ) : (
        Array.from(host.displayName.trim())[0]?.toUpperCase() || '?'
      )}
    </span>
  )
}

export function Reach({ host }: { host: Host }) {
  const { reach, latency } = host
  const text =
    reach === 'unknown'
      ? t('正在检测', 'Checking')
      : reach === 'down'
        ? t('失联', 'Unreachable')
        : t('在线', 'Online') + (latency == null ? '' : ' · ' + latency + ' ms')
  return <span className={'wb-dot ' + reach} title={text} role="img" aria-label={text} />
}

export function sections(data: State, query: string) {
  const ungrouped = { id: '', name: t('未分组', 'Ungrouped') }
  return [...data.groups, ungrouped]
    .map((group) => ({
      group,
      list: data.hosts.filter(
        (h) => (h.groupId || '') === group.id && matched(query, h.displayName, h.target, group.name),
      ),
    }))
    .filter(({ group, list }) => list.length || (!query && group.id))
}

function Overview({ data, run }: { data: State; run: Invoke }) {
  const last = data.hosts.find((h) => h.id === data.lastId)
  const [now, setNow] = useState(Date.now)
  useEffect(() => {
    const id = setInterval(() => setNow(Date.now()), 30000)
    return () => clearInterval(id)
  }, [])
  function ago(at: number) {
    const mins = Math.floor((now - at) / 60000)
    const hours = Math.floor(mins / 60)
    const days = Math.floor(hours / 24)
    const format = new Intl.RelativeTimeFormat(t('zh', 'en'), { numeric: 'always' })
    if (mins < 1) return t('刚刚', 'Just now')
    return days
      ? format.format(-days, 'day')
      : hours
        ? format.format(-hours, 'hour')
        : format.format(-mins, 'minute')
  }
  const counters = [
    { label: t('主机总数', 'Total hosts'), n: data.hosts.length, status: '' },
    { label: t('在线', 'Online'), n: data.hosts.filter((h) => h.reach === 'up').length, status: 'up' },
    {
      label: t('失联', 'Unreachable'),
      n: data.hosts.filter((h) => h.reach === 'down').length,
      status: 'down',
    },
  ]
  return (
    <section className="wb-overview card">
      {counters.map(({ label, n, status }) => (
        <div key={status} className="wb-metric">
          <span className="row muted">
            {status && <span className={'wb-dot ' + status} />}
            {label}
          </span>
          {status && !data.checks ? (
            <span className="muted">{t('检测已关闭', 'Checks off')}</span>
          ) : (
            <div className="row">
              <AnimatedCounter value={n} />
              {!status && (
                <span className="muted wb-groups-count">
                  {t(data.groups.length + ' 个分组', data.groups.length + ' groups')}
                </span>
              )}
            </div>
          )}
        </div>
      ))}
      <div className="wb-metric">
        <span className="row muted">
          <History size={14} />
          {t('最近连接', 'Last connected')}
        </span>
        {last ? (
          <div className="row">
            <span className="wb-cut" title={last.displayName}>
              {last.displayName}
            </span>
            {data.lastAt && (
              <span className="muted wb-ago" title={new Date(data.lastAt).toLocaleString()}>
                {ago(data.lastAt)}
              </span>
            )}
            <div className="spacer" />
            <Action
              label={t('重新连接', 'Reconnect')}
              icon={ArrowUpRight}
              run={() => run('connect', last.id)}
            />
          </div>
        ) : (
          <span className="muted">{t('还没有连接过主机', 'No recent connections')}</span>
        )}
      </div>
    </section>
  )
}

function HostGrid({
  data,
  query,
  edit,
  run,
  pick,
  used,
}: {
  data: State
  query: string
  edit?: OpenEditor
  run?: Invoke
  pick?: (id: string) => void
  used?: Set<string>
}) {
  const [selected, select] = useState('')
  const matches = sections(data, query)
  if (!matches.length) return <NoResults />
  return (
    <div className="wb-groups">
      {matches.map(({ group, list }) => (
        <section key={group.id}>
          {data.groups.length > 0 && (
            <header className="row wb-header">
              <Folder size={15} />
              <span className="wb-cut">{group.name}</span>
              <span className="muted">{list.length}</span>
              <span className="wb-line" />
              {group.id && edit && (
                <Action
                  label={t('编辑分组', 'Edit group')}
                  icon={Pencil}
                  run={() => edit('Group', group.id)}
                />
              )}
            </header>
          )}
          {!list.length && (
            <div className="wb-no-members muted">{t('这个分组还没有主机', 'This group is empty')}</div>
          )}
          <div className="wb-grid">
            {list.map((h) => {
              const disabled = used?.has(h.id)
              const connect = () => run?.('connect', h.id)
              return (
                <div key={h.id} className={'wb-host row ' + (!pick && selected === h.id ? 'selected' : '')}>
                  <button
                    type="button"
                    className="wb-hit"
                    disabled={disabled}
                    aria-pressed={pick ? undefined : selected === h.id}
                    title={
                      pick
                        ? h.displayName
                        : t('双击连接，单击选择', 'Double-click to connect, click to select')
                    }
                    onClick={(e) => (pick ? pick(h.id) : e.detail === 0 ? connect() : select(h.id))}
                    onDoubleClick={pick ? undefined : connect}
                  >
                    <Avatar data={data} host={h} />
                    <span className="wb-key-info">
                      <span className="row">
                        <span className="wb-cut">{h.displayName}</span>
                        {data.checks && <Reach host={h} />}
                      </span>
                      <span className="wb-address" title={h.target}>
                        {h.target}
                      </span>
                    </span>
                    {disabled && <small>{t('已在链路中', 'Already in route')}</small>}
                  </button>
                  {edit && (
                    <div className="row wb-controls">
                      <Action label={t('编辑', 'Edit')} icon={Pencil} run={() => edit('Host', h.id)} />
                      <Action label={t('连接', 'Connect')} icon={ArrowUpRight} run={connect} />
                    </div>
                  )}
                </div>
              )
            })}
          </div>
        </section>
      ))}
    </div>
  )
}

function KeyList({ data, query, edit }: { data: State; query: string; edit: OpenEditor }) {
  const keys = data.keys.filter((k) => matched(query, k.name, k.keyType, k.fingerprint))
  if (!keys.length) return <NoResults />
  return (
    <section className="wb-list">
      {keys.map((k) => (
        <div className="wb-item row" key={k.id}>
          <button className="wb-hit" onClick={() => edit('Key', k.id)}>
            <span className="wb-avatar">
              <KeyRound size={18} />
            </span>
            <span className="wb-key-info">
              <span className="row">
                <span className="wb-cut">{k.name}</span>
                <small>{k.keyType?.replace(/^ssh-/, '').toUpperCase() || t('已加密', 'Encrypted')}</small>
              </span>
              {k.fingerprint && <code className="muted wb-cut">{k.fingerprint}</code>}
            </span>
          </button>
          {k.publicKey && <Copy text={k.publicKey} label={t('复制公钥', 'Copy public key')} />}
          <Action label={t('编辑密钥', 'Edit key')} icon={Pencil} run={() => edit('Key', k.id)} />
        </div>
      ))}
    </section>
  )
}

function Routes({ data, query, edit, run }: { data: State; query: string; edit: OpenEditor; run: Invoke }) {
  const host = new Map(data.hosts.map((h) => [h.id, h]))
  const rows = data.routes.filter((r) =>
    matched(
      query,
      r.name,
      r.note,
      r.command,
      ...r.jumpHostIds.concat(r.targetHostId).map((id) => host.get(id)?.displayName),
    ),
  )
  if (!rows.length) return <NoResults />
  return (
    <section className="wb-routes">
      {rows.map((r) => (
        <article className="card wb-route" key={r.id}>
          <div className="row">
            <Layers size={16} />
            <button className="wb-title wb-cut" onClick={() => edit('Route', r.id)}>
              {r.displayName}
            </button>
            <small>{t(r.jumpHostIds.length + 1 + ' 跳', r.jumpHostIds.length + 1 + ' hops')}</small>
            <div className="spacer" />
            <Copy label={t('复制 ssh -J 命令', 'Copy ssh -J command')} text={r.command} />
            <Action label={t('编辑', 'Edit')} icon={Pencil} run={() => edit('Route', r.id)} />
            <Button variant="secondary" disabled={!r.available} onClick={() => run('connectRoute', r.id)}>
              <ArrowUpRight size={15} />
              {t('连接', 'Connect')}
            </Button>
          </div>
          <div className="wb-path">
            <Laptop size={16} />
            {[...r.jumpHostIds, r.targetHostId].map((id, i) => {
              const h = host.get(id)
              return (
                <span key={i} className="row">
                  <ArrowRight size={14} />
                  <span className={'wb-node row' + (id === r.targetHostId ? ' last' : '')}>
                    {h && <Avatar data={data} host={h} />}
                    {h?.displayName || t('主机已删除', 'Missing host')}
                  </span>
                </span>
              )
            })}
          </div>
          {!r.available ? (
            <div className="wb-error">
              {t('链路中有主机已删除，请编辑更新节点', 'Edit this route to replace missing hosts.')}
            </div>
          ) : (
            <span className="muted wb-cut" title={r.command}>
              {r.note || r.command}
            </span>
          )}
        </article>
      ))}
    </section>
  )
}

function Rules({ data, query, edit, run }: { data: State; query: string; edit: OpenEditor; run: Invoke }) {
  const [mode, setMode] = useState('all')
  const [onlyActive, setOnlyActive] = useState(false)
  const hosts = new Map(data.hosts.map((h) => [h.id, h]))
  const items = data.forwards.filter(
    (r) =>
      (mode === 'all' || r.type === mode) &&
      (!onlyActive || active(r)) &&
      matched(query, r.name, r.note, r.command, r.summary, hosts.get(r.hostId)?.displayName),
  )
  const count = data.forwards.filter((r) => r.status === 'running').length
  const types = forwardTypes()
  const status = {
    stopped: t('未运行', 'Stopped'),
    starting: t('正在启动…', 'Starting…'),
    running: t('运行中', 'Running'),
    error: t('出错', 'Error'),
  }
  return (
    <section className="stack">
      <div className="row wb-filters">
        <Choices
          name={t('类型', 'Type')}
          labels={{ all: t('全部', 'All'), ...types }}
          value={mode}
          change={(v) => {
            setMode(v)
            if (v === 'all') setOnlyActive(false)
          }}
        />
        <div className="spacer" />
        <span className="muted">{t(count + ' 个运行中', count + ' running')}</span>
        <Switch checked={onlyActive} aria-label={t('仅运行中', 'Active only')} onChange={setOnlyActive} />
        {t('仅运行中', 'Active only')}
      </div>
      {!items.length && <NoResults />}
      <div className="wb-routes">
        {items.map((r) => {
          const host = hosts.get(r.hostId)
          const bind = r.bindHost + ':' + (r.boundPort ?? r.bindPort)
          const source = r.type === 'dynamic' ? 'socks5://' + bind : bind
          const start = active(r) ? t('停止转发', 'Stop forwarding') : t('启动转发', 'Start forwarding')
          const Icon = r.type === 'remote' ? ArrowDownLeft : r.type === 'local' ? ArrowUpRight : Network
          return (
            <article key={r.id} className="card wb-route">
              <div className="row">
                <span className={'wb-dot ' + r.status} title={status[r.status]} />
                <button className="wb-title wb-cut" onClick={() => edit('Forward', r.id)}>
                  {r.displayName}
                </button>
                {r.autoStart && <small>{t('自动', 'Auto')}</small>}
                <div className="spacer" />
                <Copy text={r.address} label={t('复制监听地址', 'Copy listen address')} />
                <Action label={t('编辑', 'Edit')} icon={Pencil} run={() => edit('Forward', r.id)} />
                <Button
                  variant="secondary"
                  title={start}
                  aria-label={start}
                  disabled={!host && !active(r)}
                  onClick={() => run('toggleForward', r.id)}
                >
                  {active(r) ? <CircleStop size={15} /> : <Play size={14} />}
                  {active(r) ? t('停止', 'Stop') : t('启动', 'Start')}
                </Button>
              </div>
              <div className="wb-path">
                <span className="row">
                  <Icon size={14} />
                  {types[r.type]}
                </span>
                <code>{source}</code>
                <ArrowRight size={14} />
                <code>
                  {r.type === 'dynamic' ? t('任意目标', 'Any target') : r.targetHost + ':' + r.targetPort}
                </code>
              </div>
              {r.error || !host ? (
                <div className="wb-error">{r.error || t('关联主机已删除', 'The SSH host is missing')}</div>
              ) : (
                <div className="muted row wb-foot">
                  <span className="wb-cut" title={host.target}>
                    {host.displayName}
                  </span>
                  <span>{status[r.status]}</span>
                  {active(r) ? (
                    <>
                      <span title={t('累计连接', 'Total connections') + ' ' + r.totalConnections}>
                        {t(r.connections + ' 个连接', r.connections + ' connections')}
                      </span>
                      <span className="row">
                        <ArrowUp size={13} />
                        {r.up}
                      </span>
                      <span className="row">
                        <ArrowDown size={13} />
                        {r.down}
                      </span>
                    </>
                  ) : (
                    <span className="wb-cut">{r.note}</span>
                  )}
                </div>
              )}
            </article>
          )
        })}
      </div>
    </section>
  )
}

function NoResults() {
  return (
    <EmptyState
      title={t('没有匹配的结果', 'No matches')}
      icon={<Search size={20} />}
      description={t('试试其他关键词或筛选条件。', 'Try another search or filter.')}
    />
  )
}

function draftFor(data: State, { kind, id }: Editing) {
  const h = kind === 'Host' ? data.hosts.find((x) => x.id === id) : undefined
  const k = kind === 'Key' ? data.keys.find((x) => x.id === id) : undefined
  const g = kind === 'Group' ? data.groups.find((x) => x.id === id) : undefined
  const r = kind === 'Route' ? data.routes.find((x) => x.id === id) : undefined
  const f = kind === 'Forward' ? data.forwards.find((x) => x.id === id) : undefined
  return {
    id,
    name: k?.name || g?.name || r?.name || f?.name || '',
    note: r?.note || f?.note || '',
    label: h?.label || '',
    address: h?.address || '',
    port: String(h?.port ?? 22),
    username: h?.username || '',
    groupId: h?.groupId || '',
    newGroupName: '',
    icon: h?.icon ?? ({ kind: 'letter' } as AvatarSpec),
    authMethod: h?.authMethod || 'password',
    keyId: h?.keyId || '',
    privateKey: '',
    password: '',
    passphrase: '',
    jumpHostIds: r?.jumpHostIds || [],
    targetHostId: r?.targetHostId || '',
    type: f?.type || ('local' as Mode),
    hostId: f?.hostId || data.hosts[0]?.id || '',
    bindHost: f?.bindHost || '127.0.0.1',
    bindPort: String(f?.bindPort || ''),
    targetHost: f?.targetHost || '127.0.0.1',
    targetPort: String(f?.targetPort || ''),
    autoStart: f?.autoStart || false,
  }
}
type Draft = ReturnType<typeof draftFor>
type Fields = { data: State; d: Draft; patch: (values: Partial<Draft>) => void }
type TextProp = { [P in keyof Draft]: Draft[P] extends string ? P : never }[keyof Draft]

function TextBox({
  d,
  patch,
  field,
  label,
  hint,
  port,
  autoFocus,
}: Omit<Fields, 'data'> & {
  field: TextProp
  label: string
  hint?: string
  port?: boolean
  autoFocus?: boolean
}) {
  return (
    <Field label={label}>
      <Input
        aria-label={label}
        autoComplete="off"
        autoFocus={autoFocus}
        inputMode={port ? 'numeric' : undefined}
        placeholder={hint}
        spellCheck={false}
        maxLength={port ? 5 : field === 'newGroupName' ? 40 : undefined}
        value={d[field] as string}
        onChange={(e) => patch({ [field]: port ? e.target.value.replace(/\D/g, '') : e.target.value })}
      />
    </Field>
  )
}

function SecretInput({
  value,
  label,
  change,
}: {
  value: string
  label: string
  change: (v: string) => void
}) {
  const [show, setShow] = useState(false)
  return (
    <Field label={label}>
      <div className="wb-secret">
        <Input
          aria-label={label}
          type={show ? 'text' : 'password'}
          value={value}
          spellCheck={false}
          onChange={(e) => change(e.target.value)}
          autoComplete="new-password"
        />
        <Action
          label={show ? t('隐藏', 'Hide') : t('显示', 'Show')}
          icon={show ? EyeOff : Eye}
          run={() => setShow(!show)}
        />
      </div>
    </Field>
  )
}

function PrivateKeyFields({
  d,
  patch,
  saved,
  onError,
}: Omit<Fields, 'data'> & {
  saved: boolean
  onError: (msg: string) => void
}) {
  async function importKey() {
    try {
      const file = await call<{ name: string; privateKey: string } | null>('workbench.importKey')
      if (file)
        patch({ privateKey: file.privateKey, ...(saved && !d.name.trim() ? { name: file.name } : {}) })
    } catch (e) {
      onError(errorText(e))
    }
  }
  return (
    <>
      <div className="wb-key-field">
        <div className="row">
          {t('私钥', 'Private key')}
          <div className="spacer" />
          <Button variant="ghost" type="button" onClick={importKey}>
            <FileUp size={14} />
            {t('从文件导入', 'Import file')}
          </Button>
        </div>
        <textarea
          rows={5}
          aria-label={t('私钥', 'Private key')}
          value={d.privateKey}
          spellCheck={false}
          autoComplete="off"
          placeholder="-----BEGIN OPENSSH PRIVATE KEY-----"
          onChange={(e) => patch({ privateKey: e.target.value })}
        />
      </div>
      <SecretInput
        label={t('私钥口令', 'Passphrase')}
        value={d.passphrase}
        change={(passphrase) => patch({ passphrase })}
      />
      <span className="wb-hint">
        {t('密钥已加密时，留空会在连接时询问。', 'Leave blank to enter the passphrase when connecting.')}
      </span>
    </>
  )
}

function Appearance({ data, d, patch }: Fields) {
  const { icon, address } = d
  useEffect(() => {
    if (icon.kind !== 'flag' || !address.trim()) return
    const id = setTimeout(() => call('workbench.geo', { address }).catch(() => {}), 600)
    return () => clearTimeout(id)
  }, [icon.kind, address])
  return (
    <div className="wb-appearance">
      <div className="row">
        <Avatar data={data} host={{ displayName: d.label || address, icon, address }} />
        <Choices
          value={icon.kind}
          name={t('主机图标', 'Host icon')}
          labels={{ letter: t('首字母', 'Initial'), icon: t('图标', 'Symbol'), flag: t('国旗', 'Flag') }}
          change={(kind) =>
            patch({ icon: { ...icon, kind, symbol: kind === 'icon' ? icon.symbol || 'dns' : undefined } })
          }
        />
      </div>
      {icon.kind === 'icon' && (
        <div className="wb-icons">
          {Object.entries(symbols).map(([name, Icon]) => (
            <button
              type="button"
              key={name}
              title={name}
              aria-label={name}
              aria-pressed={icon.symbol === name}
              onClick={() => patch({ icon: { ...icon, symbol: name } })}
            >
              <Icon size={16} />
            </button>
          ))}
        </div>
      )}
      {icon.kind === 'flag' ? (
        <span className="wb-hint">
          {t(
            '使用 ipwho.is 查询公网 IP 所在地，无法定位时使用首字母。',
            'Looks up the public IP via ipwho.is. Falls back to an initial.',
          )}
        </span>
      ) : (
        <div className="wb-colors">
          {[undefined, ...colors].map((color) => (
            <button
              type="button"
              key={color || 'auto'}
              aria-pressed={color === icon.color}
              aria-label={color ? colorOf(color) : t('跟随主题', 'Use theme')}
              title={color ? colorOf(color) : t('跟随主题', 'Use theme')}
              style={{ background: colorOf(color) }}
              onClick={() => patch({ icon: { ...icon, color } })}
            >
              {color === icon.color && <Check size={12} />}
            </button>
          ))}
        </div>
      )}
    </div>
  )
}

function HostFields({ data, d, patch, onError }: Fields & { onError: (msg: string) => void }) {
  const [addingGroup, setAddingGroup] = useState(Boolean(d.newGroupName))
  const missingKey = !!d.keyId && !data.keys.some((k) => k.id === d.keyId)
  const props = { d, patch }
  return (
    <>
      <div className="wb-pair">
        <TextBox {...props} field="label" label={t('名称', 'Name')} hint={t('可选', 'Optional')} />
        <div className="row wb-group-edit">
          {addingGroup ? (
            <TextBox {...props} field="newGroupName" autoFocus label={t('新分组名称', 'New group name')} />
          ) : (
            <Field label={t('分组', 'Group')}>
              <Select
                value={d.groupId || '_none'}
                onChange={(v) => patch({ groupId: v === '_none' ? '' : v })}
                options={[
                  { value: '_none', label: t('未分组', 'Ungrouped') },
                  ...data.groups.map((g) => ({ value: g.id, label: g.name })),
                ]}
              />
            </Field>
          )}
          <Action
            icon={addingGroup ? X : FolderPlus}
            label={addingGroup ? t('取消新建', 'Cancel new group') : t('新建分组', 'New group')}
            run={() => {
              if (addingGroup) patch({ newGroupName: '' })
              setAddingGroup(!addingGroup)
            }}
          />
        </div>
      </div>
      <div className="wb-address">
        <TextBox
          {...props}
          field="address"
          label={t('地址', 'Address')}
          hint={t('IP 或域名', 'IP or hostname')}
        />
        <TextBox {...props} field="port" label={t('端口', 'Port')} port />
      </div>
      <div className="wb-pair">
        <TextBox {...props} field="username" label={t('用户名', 'Username')} />
        <Field label={t('认证方式', 'Authentication')}>
          <Choices
            name={t('认证方式', 'Authentication')}
            value={d.authMethod}
            change={(authMethod) => patch({ authMethod })}
            labels={{ password: t('密码', 'Password'), key: t('私钥', 'Private key') }}
          />
        </Field>
      </div>
      {d.authMethod === 'password' ? (
        <>
          <SecretInput
            label={t('密码', 'Password')}
            value={d.password}
            change={(password) => patch({ password })}
          />
          <span className="wb-hint">
            {t(
              '密码保存在保险库中，留空则每次连接时询问。',
              'Stored in the vault. Leave blank to be prompted at each connection.',
            )}
          </span>
        </>
      ) : (
        <>
          <Field label={t('密钥来源', 'Key source')}>
            <Select
              value={d.keyId || '_paste'}
              onChange={(v) => patch({ keyId: v === '_paste' ? '' : v })}
              options={[
                { value: '_paste', label: t('粘贴或导入私钥', 'Paste or import a key') },
                ...(missingKey ? [{ value: d.keyId, label: t('密钥已删除', 'Missing key') }] : []),
                ...data.keys.map((k) => ({ value: k.id, label: k.name })),
              ]}
            />
          </Field>
          {!d.keyId && <PrivateKeyFields {...props} saved={false} onError={onError} />}
        </>
      )}
      <Appearance {...props} data={data} />
    </>
  )
}

function Preview({ command }: { command: string }) {
  return (
    <div className="wb-preview">
      <div className="row muted">
        {t('等效 SSH 命令', 'Equivalent SSH command')}
        <div className="spacer" />
        <Copy label={t('复制命令', 'Copy command')} text={command} />
      </div>
      <code>{command}</code>
    </div>
  )
}

function RouteFields({ d, patch, data }: Fields) {
  const [picking, setPicking] = useState<number | 'end'>()
  const [query, setQuery] = useState('')
  const jumps = d.jumpHostIds
  const hosts = new Map(data.hosts.map((h) => [h.id, h]))
  const target = hosts.get(d.targetHostId)
  const last = hosts.get(jumps[jumps.length - 1] || '')
  const chain = jumps.map((id) => hosts.get(id)?.target || '?').join(',')
  function move(i: number, by: number) {
    const ids = jumps.slice()
    ids.splice(i + by, 0, ...ids.splice(i, 1))
    patch({ jumpHostIds: ids })
  }
  function pick(id: string) {
    if (picking === 'end') patch({ targetHostId: id })
    else if (picking !== undefined) {
      const ids = jumps.slice()
      ids[picking] = id
      patch({ jumpHostIds: ids })
    }
    setPicking(undefined)
    setQuery('')
  }
  const missing = t('主机已删除', 'Missing host')
  return (
    <>
      <TextBox
        d={d}
        patch={patch}
        field="name"
        label={t('连接名称', 'Route name')}
        hint={t('留空按节点命名', 'Defaults to the host names')}
      />
      <div className="wb-chain">
        <div className="row muted">
          <Laptop size={16} />
          {t('本机', 'This computer')}
        </div>
        {jumps.map((id, i) => {
          const h = hosts.get(id)
          return (
            <div key={id} className="row wb-hop">
              <span className="wb-step">{i + 1}</span>
              <button
                type="button"
                className="wb-hit"
                title={t('更换节点', 'Replace host')}
                onClick={() => setPicking(i)}
              >
                {h && <Avatar host={h} data={data} />}
                <span className="wb-cut">{h?.displayName || missing}</span>
              </button>
              <Action
                icon={ChevronUp}
                label={t('上移', 'Move up')}
                disabled={i === 0}
                run={() => move(i, -1)}
              />
              <Action
                icon={ChevronDown}
                label={t('下移', 'Move down')}
                disabled={i === jumps.length - 1}
                run={() => move(i, 1)}
              />
              <Action icon={Pencil} label={t('更换节点', 'Replace host')} run={() => setPicking(i)} />
              <Action
                icon={X}
                label={t('移除节点', 'Remove hop')}
                run={() => patch({ jumpHostIds: jumps.filter((_, j) => j !== i) })}
              />
            </div>
          )
        })}
        <Button type="button" variant="secondary" onClick={() => setPicking(jumps.length)}>
          <Plus size={14} />
          {t('新增中间节点', 'Add jump host')}
        </Button>
        <div className="row wb-hop">
          <span className="wb-step">
            <ArrowRight size={13} />
          </span>
          {target && <Avatar data={data} host={target} />}
          <span className="wb-cut">
            {target ? target.displayName : d.targetHostId ? missing : t('结束节点', 'Destination')}
          </span>
          <div className="spacer" />
          <Button type="button" variant="secondary" onClick={() => setPicking('end')}>
            {target ? t('更换节点', 'Change host') : t('选择结束节点', 'Choose destination')}
          </Button>
        </div>
      </div>
      {last && target && (
        <span className="wb-hint">
          {t(
            '目标节点「' + target.displayName + '」仅可见来自「' + last.displayName + '」的 SSH 连接',
            target.displayName + ' sees connections from ' + last.displayName + '.',
          )}
        </span>
      )}
      <TextBox d={d} patch={patch} field="note" label={t('备注', 'Note')} hint={t('可选', 'Optional')} />
      {chain && target && (
        <Preview
          command={
            'ssh -J ' +
            chain +
            (target.port === 22 ? '' : ' -p ' + target.port) +
            ' ' +
            target.username +
            '@' +
            target.address
          }
        />
      )}
      {picking !== undefined && (
        <Dialog
          title={
            picking === 'end'
              ? t('选择结束节点', 'Choose destination')
              : t('选择中间节点', 'Choose jump host')
          }
          wide
          onClose={() => {
            setPicking(undefined)
            setQuery('')
          }}
        >
          <div className="stack">
            <SearchBox label={t('搜索主机', 'Search hosts')} value={query} change={setQuery} />
            <HostGrid
              data={data}
              query={query.trim().toLowerCase()}
              pick={pick}
              used={new Set([...jumps, d.targetHostId])}
            />
          </div>
        </Dialog>
      )}
    </>
  )
}

function ForwardFields({ d, patch, data }: Fields) {
  const host = data.hosts.find((h) => h.id === d.hostId)
  const remote = d.type === 'remote'
  const dynamic = d.type === 'dynamic'
  const flag = remote ? '-R' : dynamic ? '-D' : '-L'
  const spec =
    d.bindHost + ':' + (d.bindPort || '?') + (dynamic ? '' : ':' + d.targetHost + ':' + (d.targetPort || '?'))
  const labels = forwardTypes()
  const descriptions = {
    local: t(
      '本机监听端口，经 SSH 主机访问远程目标。',
      'Listen locally and reach the remote target through the SSH host.',
    ),
    remote: t(
      '远程主机监听端口，转发至本机或局域网服务。',
      'Listen on the remote host and forward to a local service.',
    ),
    dynamic: t(
      '在本机提供通过 SSH 主机访问的 SOCKS5 代理。',
      'Run a local SOCKS5 proxy through the SSH host.',
    ),
  }
  const props = { d, patch }
  return (
    <>
      <Choices
        name={t('转发类型', 'Forwarding type')}
        labels={labels}
        value={d.type}
        change={(type) =>
          patch({ type: type as Mode, bindPort: type === 'dynamic' && !d.bindPort ? '1080' : d.bindPort })
        }
      />
      <span className="wb-hint">{descriptions[d.type]}</span>
      <TextBox {...props} field="name" label={t('名称', 'Name')} hint={t('可选', 'Optional')} />
      <Field label={t('SSH 主机', 'SSH host')}>
        <Select
          options={[
            ...(!host ? [{ value: d.hostId || '_missing', label: t('请选择主机', 'Choose a host') }] : []),
            ...data.hosts.map((h) => ({ value: h.id, label: h.displayName + ' · ' + h.target })),
          ]}
          value={d.hostId || '_missing'}
          onChange={(hostId) => patch({ hostId })}
        />
      </Field>
      <div className="wb-address">
        <TextBox
          {...props}
          field="bindHost"
          label={remote ? t('远程监听地址', 'Remote bind address') : t('本地监听地址', 'Local bind address')}
        />
        <TextBox {...props} field="bindPort" port label={t('监听端口', 'Listen port')} />
      </div>
      {remote && d.bindHost === '0.0.0.0' && (
        <span className="wb-hint">
          {t(
            '远程监听所有接口需要服务器允许 GatewayPorts。',
            'Binding all interfaces requires GatewayPorts on the server.',
          )}
        </span>
      )}
      {!dynamic && (
        <div className="wb-address">
          <TextBox
            {...props}
            field="targetHost"
            label={remote ? t('本地目标地址', 'Local target') : t('远程目标地址', 'Remote target')}
          />
          <TextBox {...props} field="targetPort" port label={t('目标端口', 'Target port')} />
        </div>
      )}
      <div className="row">
        <Switch
          checked={d.autoStart}
          aria-label={t('连接主机时自动启动', 'Start when connecting to this host')}
          onChange={(autoStart) => patch({ autoStart })}
        />
        {t('连接主机时自动启动', 'Start when connecting to this host')}
      </div>
      <TextBox {...props} field="note" label={t('备注', 'Note')} hint={t('可选', 'Optional')} />
      {host && (
        <Preview
          command={
            'ssh -N' +
            (host.port === 22 ? '' : ' -p ' + host.port) +
            ' ' +
            flag +
            ' ' +
            spec +
            ' ' +
            host.username +
            '@' +
            host.address
          }
        />
      )}
    </>
  )
}

function captions(kind: Kind) {
  return {
    Host: [t('新建主机', 'New host'), t('编辑主机', 'Edit host')],
    Group: [t('新建分组', 'New group'), t('编辑分组', 'Edit group')],
    Key: [t('添加密钥', 'Add key'), t('编辑密钥', 'Edit key')],
    Route: [t('新建洋葱连接', 'New route'), t('编辑洋葱连接', 'Edit route')],
    Forward: [t('新建转发', 'New rule'), t('编辑转发', 'Edit rule')],
  }[kind]
}

function deleteMessage(data: State, { kind, id }: Editing) {
  if (kind === 'Group') return t('分组内的主机会移至未分组。', 'Hosts in this group will move to Ungrouped.')
  if (kind === 'Key') {
    const n = data.hosts.filter((h) => h.keyId === id).length
    return n
      ? t(
          n + ' 台主机正在使用此密钥，删除后需重新配置。',
          n + ' hosts use this key and will need another key.',
        )
      : t('密钥和已存储的口令将永久删除。', 'The key and its passphrase will be permanently deleted.')
  }
  if (kind === 'Route') return t('删除连接不会删除其中的主机。', 'The hosts in this route will be kept.')
  if (kind === 'Forward')
    return t('正在运行的转发会停止，规则将被删除。', 'This tunnel will stop and its rule will be removed.')
  return t(
    '主机及其保存的凭据会被永久删除，关联的链路和转发可能失效。',
    'The host and its credentials will be deleted. Related routes and forwarding rules may stop working.',
  )
}

// Send only the fields belonging to this editor and the chosen login method.
function toRequest(kind: Kind, d: Draft) {
  const { id, name, note, privateKey, passphrase } = d
  switch (kind) {
    case 'Group':
      return { id, name }
    case 'Key':
      return { id, name, privateKey, passphrase }
    case 'Host': {
      const { label, address, port, username, groupId, newGroupName, icon, authMethod, keyId, password } = d
      return {
        id,
        label,
        address,
        port,
        username,
        groupId,
        newGroupName,
        icon,
        authMethod,
        ...(authMethod === 'password' ? { password } : keyId ? { keyId } : { privateKey, passphrase }),
      }
    }
    case 'Route':
      return { id, name, note, jumpHostIds: d.jumpHostIds, targetHostId: d.targetHostId }
    case 'Forward': {
      const { type, hostId, bindHost, bindPort, targetHost, targetPort, autoStart } = d
      return {
        id,
        name,
        note,
        type,
        hostId,
        bindHost,
        bindPort,
        autoStart,
        ...(type === 'dynamic' ? {} : { targetHost, targetPort }),
      }
    }
  }
}

function Editor({ data, editing, close }: { data: State; editing: Editing; close: () => void }) {
  const { kind, id } = editing
  const [d, update] = useState(() => draftFor(data, editing))
  const baseline = useRef(d)
  const [confirm, setConfirm] = useState<'delete' | 'discard'>()
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [ready, setReady] = useState(!id || (kind !== 'Host' && kind !== 'Key'))
  const savedKey = kind === 'Key' ? data.keys.find((k) => k.id === id) : undefined
  const title = captions(kind)[id ? 1 : 0]
  useEffect(() => {
    if (ready) return
    let live = true
    call<Partial<Draft>>('workbench.' + (kind === 'Key' ? 'keySecrets' : 'hostSecrets'), { id })
      .then((result) => {
        if (!live) return
        baseline.current = { ...baseline.current, ...result }
        update(baseline.current)
        setReady(true)
      })
      .catch((e) => {
        if (live) setError(errorText(e))
      })
    return () => {
      live = false
    }
  }, [kind, id, ready])
  function patch(values: Partial<Draft>) {
    update((previous) => ({ ...previous, ...values }))
    setError('')
  }
  function maybeClose() {
    if (busy) return
    if (confirm) {
      setConfirm(undefined)
      return
    }
    if (JSON.stringify(d) !== JSON.stringify(baseline.current)) setConfirm('discard')
    else close()
  }
  async function submit(remove = false) {
    if (busy || !ready) return
    setError('')
    setBusy(true)
    try {
      await call('workbench.' + (remove ? 'delete' : 'save') + kind, remove ? { id } : toRequest(kind, d))
      close()
    } catch (e) {
      setError(errorText(e))
      setBusy(false)
      setConfirm(undefined)
    }
  }
  const props = { data, d, patch }
  const name =
    baseline.current.label ||
    baseline.current.address ||
    baseline.current.name ||
    (kind === 'Route'
      ? data.routes.find((r) => r.id === id)?.displayName
      : data.forwards.find((r) => r.id === id)?.displayName)
  if (confirm) {
    const deleting = confirm === 'delete'
    return (
      <Dialog
        title={
          deleting
            ? t('删除「' + name + '」？', 'Delete “' + name + '”?')
            : t('放弃未保存的修改？', 'Discard unsaved changes?')
        }
        onClose={maybeClose}
        footer={
          <>
            <Button disabled={busy} onClick={maybeClose}>
              {deleting ? t('取消', 'Cancel') : t('继续编辑', 'Keep editing')}
            </Button>
            <Button disabled={busy} variant="danger" onClick={() => (deleting ? submit(true) : close())}>
              {deleting ? t('删除', 'Delete') : t('放弃修改', 'Discard')}
            </Button>
          </>
        }
      >
        <div className="muted">
          {deleting
            ? deleteMessage(data, editing)
            : t('当前编辑的内容将不会保存。', 'Your edits will be lost.')}
        </div>
      </Dialog>
    )
  }
  return (
    <Dialog
      title={title}
      onClose={maybeClose}
      wide={kind !== 'Group'}
      footer={
        <>
          {id && (
            <Button
              variant="ghost"
              disabled={busy || !ready}
              className="wb-remove"
              onClick={() => setConfirm('delete')}
            >
              <Trash2 size={15} />
              {t('删除', 'Delete')}
            </Button>
          )}
          <div className="spacer" />
          <Button variant="secondary" disabled={busy} onClick={maybeClose}>
            {t('取消', 'Cancel')}
          </Button>
          <Button variant="primary" disabled={busy || !ready} onClick={() => submit()}>
            {busy ? t('保存中…', 'Saving…') : t('保存', 'Save')}
          </Button>
        </>
      }
    >
      <div
        className="stack wb-fields"
        onKeyDown={(e) => {
          if (
            e.key === 'Enter' &&
            !e.nativeEvent.isComposing &&
            e.target instanceof HTMLInputElement &&
            e.currentTarget.contains(e.target)
          ) {
            e.preventDefault()
            void submit()
          }
        }}
      >
        {!ready && !error && <span className="muted">{t('读取中…', 'Loading…')}</span>}
        {ready && kind === 'Host' && <HostFields {...props} onError={setError} />}
        {ready && kind === 'Group' && (
          <TextBox {...props} autoFocus field="name" label={t('分组名称', 'Group name')} />
        )}
        {ready && kind === 'Key' && (
          <>
            <TextBox {...props} field="name" label={t('名称', 'Name')} autoFocus />
            <PrivateKeyFields {...props} saved onError={setError} />
            {savedKey?.fingerprint && d.privateKey === baseline.current.privateKey && (
              <div className="wb-preview">
                <div className="row muted">
                  {t('密钥指纹', 'Fingerprint')}
                  <div className="spacer" />
                  {savedKey.publicKey && (
                    <Copy text={savedKey.publicKey} label={t('复制公钥', 'Copy public key')} />
                  )}
                </div>
                <code>{savedKey.fingerprint}</code>
              </div>
            )}
          </>
        )}
        {ready && kind === 'Route' && <RouteFields {...props} />}
        {ready && kind === 'Forward' && <ForwardFields {...props} />}
        {error && (
          <div role="alert" className="wb-error">
            {error}
          </div>
        )}
      </div>
    </Dialog>
  )
}

export function Workbench({
  page,
  createHost,
  handled,
}: {
  page: string
  createHost?: boolean
  handled?: () => void
}) {
  const data = useApp().workbench as State
  const [searches, setSearches] = useState<Record<string, string>>({})
  const [editing, setEditing] = useState<Editing>()
  useEffect(() => {
    if (createHost && page === 'hosts') {
      setEditing({ kind: 'Host' })
      handled?.()
    }
  }, [page, createHost, handled])
  const [error, setError] = useState('')
  if (!data) return null
  const search = searches[page] || ''
  const query = search.trim().toLowerCase()
  const edit: OpenEditor = (kind, id) => setEditing({ kind, id })
  const run: Invoke = (op, id) => {
    setError('')
    call('workbench.' + op, { id }).catch((e) => setError(errorText(e)))
  }
  const kind: Kind =
    page === 'keys' ? 'Key' : page === 'onion' ? 'Route' : page === 'forwarding' ? 'Forward' : 'Host'
  const [title, searchLabel, emptyTitle, description, count] = (
    {
      Host: [
        t('主机', 'Hosts'),
        t('搜索主机', 'Search hosts'),
        t('还没有主机', 'No hosts yet'),
        t(
          '添加 SSH 主机后，双击主机即可开始会话。',
          'Add an SSH host, then double-click it to start a session.',
        ),
        data.hosts.length + data.groups.length,
      ],
      Route: [
        t('洋葱连接', 'Multi-hop SSH'),
        t('搜索连接或节点', 'Search routes or hosts'),
        t('还没有洋葱连接', 'No routes yet'),
        t(
          '选择跳板和目标主机，保存常用的多跳 SSH 链路。',
          'Choose jump hosts and a destination to save an SSH route.',
        ),
        data.routes.length,
      ],
      Forward: [
        t('端口转发', 'Port forwarding'),
        t('搜索规则或端口', 'Search rules or ports'),
        t('还没有转发规则', 'No forwarding rules'),
        t(
          '通过 SSH 转发本地或远程端口，也可创建 SOCKS5 代理。',
          'Forward local or remote ports, or create a SOCKS5 proxy over SSH.',
        ),
        data.forwards.length,
      ],
      Key: [
        t('密钥', 'Keys'),
        t('搜索密钥或指纹', 'Search keys or fingerprints'),
        t('还没有密钥', 'No keys yet'),
        t(
          '导入 OpenSSH 或 PEM 私钥，供多台主机使用。',
          'Import an OpenSSH or PEM private key to reuse it across hosts.',
        ),
        data.keys.length,
      ],
    } as const satisfies Record<Exclude<Kind, 'Group'>, readonly [string, string, string, string, number]>
  )[kind]
  const needsHost = (kind === 'Route' || kind === 'Forward') && !data.hosts.length
  const EmptyIcon = { Host: Server, Key: KeyRound, Route: Layers, Forward: Network }[kind]
  const loading = data.loading?.[page]
  const loadError = data.errors?.[page]
  return (
    <div className="page wb-page" key={page}>
      <header className="page-head wb-page-head">
        <h1>{title}</h1>
        <div className="spacer" />
        {count > 0 && (
          <SearchBox
            value={search}
            change={(v) => setSearches((s) => ({ ...s, [page]: v }))}
            label={searchLabel}
          />
        )}
        {kind === 'Host' && data.checks && !!data.hosts.length && (
          <Action icon={RefreshCw} label={t('刷新状态', 'Refresh status')} run={() => run('refresh')} />
        )}
        {kind === 'Host' && (
          <Button disabled={loading || !!loadError} onClick={() => edit('Group')}>
            <FolderPlus size={15} />
            {t('新建分组', 'New group')}
          </Button>
        )}
        {kind === 'Forward' && data.forwards.some(active) && (
          <Button onClick={() => run('stopAll')}>
            <CircleStop size={15} />
            {t('全部停止', 'Stop all')}
          </Button>
        )}
        <Button
          variant="primary"
          disabled={loading || !!loadError}
          onClick={() => edit(needsHost ? 'Host' : kind)}
        >
          <Plus size={15} />
          {captions(needsHost ? 'Host' : kind)[0]}
        </Button>
      </header>
      {error && (
        <div className="wb-error row" role="alert">
          {error}
          <div className="spacer" />
          <Action label={t('关闭', 'Close')} icon={X} run={() => setError('')} />
        </div>
      )}
      {loading ? (
        <div className="muted">{t('读取中…', 'Loading…')}</div>
      ) : loadError ? (
        <div className="wb-error">{loadError}</div>
      ) : !count ? (
        <EmptyState
          className="wb-empty"
          title={emptyTitle}
          icon={<EmptyIcon size={26} />}
          description={needsHost ? t('请先添加一台 SSH 主机。', 'Add an SSH host first.') : description}
        />
      ) : kind === 'Host' ? (
        <>
          {data.overview && !query && <Overview data={data} run={run} />}
          <HostGrid data={data} query={query} edit={edit} run={run} />
        </>
      ) : kind === 'Route' ? (
        <Routes data={data} query={query} edit={edit} run={run} />
      ) : kind === 'Key' ? (
        <KeyList data={data} query={query} edit={edit} />
      ) : (
        <Rules data={data} query={query} edit={edit} run={run} />
      )}
      {editing && <Editor data={data} editing={editing} close={() => setEditing(undefined)} />}
    </div>
  )
}
