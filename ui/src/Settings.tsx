import { useEffect, useLayoutEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import {
  Activity,
  ArrowUpRight,
  Check,
  Copy,
  Download,
  Eye,
  EyeOff,
  Globe,
  Info,
  KeyRound,
  LockKeyhole,
  Monitor,
  Moon,
  Network,
  Paintbrush,
  PanelsTopLeft,
  RefreshCw,
  RotateCcw,
  ScrollText,
  Shapes,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  SquareTerminal,
  Sun,
  Trash2,
  type LucideIcon,
} from 'lucide-react'
import { call, t, useApp } from './bridge'
import { Button, Dialog, Empty, Field, Input, Progress, Select, Switch } from './ui'
import { AiSettings, McpSettings } from './Assistant'
import appIcon from '../../assets/branding/app_icon.png?inline'
import './settings.css'

const sections = [
  ['general', SlidersHorizontal, '通用', 'General'],
  ['appearance', Paintbrush, '外观', 'Appearance'],
  ['reachability', Activity, '连通性', 'Reachability'],
  ['ssh', SquareTerminal, 'SSH 终端', 'SSH terminal'],
  ['proxy', Globe, '网络代理', 'Network proxy'],
  ['ai', Sparkles, 'AI 助手', 'AI assistant'],
  ['mcp', Network, 'MCP 服务', 'MCP server'],
  ['security', ShieldCheck, '安全', 'Security'],
  ['logs', ScrollText, '诊断', 'Diagnostics'],
  ['about', Info, '关于', 'About'],
] as const

type Section = (typeof sections)[number][0]
type ProxyTarget = 'ai' | 'ssh'
type PasswordAction = 'set' | 'change' | 'remove'
const message = (e: unknown) => (e instanceof Error ? e.message : String(e))
const set = (key: string, value: unknown) => call('settings.set', { key, value })
const option = (value: string, label: string) => ({ value, label })
const seconds = (n: number) => {
  if (!n) return t('关闭', 'Off')
  if (n % 60 === 0) return n / 60 + t(' 分钟', n === 60 ? ' minute' : ' minutes')
  return n + t(' 秒', n === 1 ? ' second' : ' seconds')
}

function Preference({ title, detail, children }: { title: string; detail?: ReactNode; children: ReactNode }) {
  return (
    <div className="pref-entry">
      <div>
        <div className="pref-label">{title}</div>
        {detail && <div className="pref-help muted">{detail}</div>}
      </div>
      <div className="pref-control">{children}</div>
    </div>
  )
}

function Toggle({ name, title, detail }: { name: string; title: string; detail?: string }) {
  const s = useApp().settings
  return (
    <Preference title={title} detail={detail}>
      <Switch aria-label={title} checked={!!s[name]} onChange={(v) => set(name, v)} />
    </Preference>
  )
}

function NumberChoice({
  name,
  title,
  values,
  label = seconds,
  detail,
}: {
  name: string
  title: string
  values: number[]
  label?: (n: number) => string
  detail?: string
}) {
  const n = useApp().settings[name]
  const choices = [...new Set<number>([...values, n])].sort((a, b) => a - b)
  return (
    <Preference title={title} detail={detail}>
      <Select
        aria-label={title}
        value={String(n)}
        onChange={(v) => set(name, Number(v))}
        options={choices.map((v) => option(String(v), label(v)))}
      />
    </Preference>
  )
}

function FrameworkChoice() {
  const selected = useApp().settings.uiFramework === 'material3' ? 'material3' : 'arc'
  const [error, setError] = useState('')
  const options = [
    ['arc', 'Arc UI', PanelsTopLeft],
    ['material3', 'Material Design 3', Shapes],
  ] as const
  return (
    <section className="card pref-framework">
      <div className="row">
        <span className="pref-label" id="framework-label">
          {t('界面框架', 'UI framework')}
        </span>
        <span className="spacer" />
        <span className="muted">{t('当前使用 Arc UI', 'Currently using Arc UI')}</span>
      </div>
      <div
        className="pref-framework-options"
        role="radiogroup"
        aria-labelledby="framework-label"
        aria-describedby="framework-help"
      >
        {options.map(([value, label, Icon]) => (
          <label key={value} className="pref-framework-card" data-selected={selected === value}>
            <Icon size={20} aria-hidden="true" />
            <span>{label}</span>
            <input
              type="radio"
              name="uiFramework"
              value={value}
              checked={selected === value}
              onChange={() => {
                setError('')
                set('uiFramework', value).catch((e) => setError(message(e)))
              }}
            />
          </label>
        ))}
      </div>
      <div className="pref-help muted" id="framework-help" role="status">
        {selected === 'material3'
          ? t(
              '完全退出并重新打开 UESSH 后将切换到 Material Design 3。退出前可继续使用当前会话。',
              'Quit UESSH completely and reopen it to switch to Material Design 3. Your sessions stay open until you quit.',
            )
          : t(
              '更改界面框架后，需完全退出并重新打开 UESSH 才能生效。退出前可继续使用当前会话。',
              'To apply a change, quit UESSH completely and reopen it. Your sessions stay open until you quit.',
            )}
      </div>
      {error && (
        <div className="pref-error" role="alert">
          {error}
        </div>
      )}
    </section>
  )
}

function Appearance() {
  const s = useApp().settings
  const themes: [string, string, LucideIcon][] = [
    ['system', t('跟随系统', 'System'), Monitor],
    ['light', t('浅色', 'Light'), Sun],
    ['dark', t('深色', 'Dark'), Moon],
  ]
  return (
    <div className="stack">
      <FrameworkChoice />
      <section className="card pref-themes" aria-label={t('主题', 'Theme')}>
        {themes.map(([mode, label, Icon]) => (
          <button
            key={mode}
            className={'pref-theme pref-theme-' + mode}
            aria-pressed={s.themeMode === mode}
            onClick={() => set('themeMode', mode)}
          >
            <span className="pref-sample" aria-hidden="true">
              <span />
              <span />
              <span />
              <span />
              <span />
            </span>
            <span className="row">
              <Icon size={15} />
              {label}
              <span className="spacer" />
              {s.themeMode === mode && <Check size={15} />}
            </span>
          </button>
        ))}
      </section>
      <section className="card pref-section">
        <Toggle
          name="followSystemAccent"
          title={t('使用系统强调色', 'System accent color')}
          detail={t(
            '按钮和选择控件跟随桌面配色。',
            'Use the desktop accent on buttons and selected controls.',
          )}
        />
        <Preference title={t('界面语言', 'Language')}>
          <Select
            aria-label={t('界面语言', 'Language')}
            value={s.language}
            onChange={(v) => set('language', v)}
            options={[
              option('system', t('跟随系统', 'System')),
              option('zh', '简体中文'),
              option('en', 'English'),
            ]}
          />
        </Preference>
        <Toggle
          name="showHostOverview"
          title={t('主机概览', 'Host overview')}
          detail={t(
            '在主机列表上方显示连接和在线统计。',
            'Show connection and availability statistics above the hosts list.',
          )}
        />
      </section>
    </div>
  )
}

function TerminalSettings() {
  const s = useApp().settings
  const labels: Record<string, string> = {
    command: t('命令', 'Command'),
    dangerous: t('危险命令', 'Dangerous command'),
    option: t('选项', 'Option'),
    string: t('字符串', 'String'),
    variable: t('变量', 'Variable'),
    operator: t('操作符', 'Operator'),
    comment: t('注释', 'Comment'),
  }
  const color = (token: string) =>
    '#' +
    ((s.highlightColors?.[token] ?? s.highlightDefaults?.[token] ?? 0xffffff) & 0xffffff)
      .toString(16)
      .padStart(6, '0')
  return (
    <div className="stack">
      <section className="card pref-section">
        <Toggle
          name="autoReconnect"
          title={t('自动重连', 'Automatic reconnection')}
          detail={t('当 SSH 连接意外中断时重试。', 'Retry when an SSH session disconnects unexpectedly.')}
        />
        {s.autoReconnect && (
          <>
            <NumberChoice
              name="reconnectAttempts"
              title={t('最大重试次数', 'Maximum retries')}
              values={[1, 2, 3, 5, 10]}
              label={(n) => n + t(' 次', n === 1 ? ' attempt' : ' attempts')}
            />
            <NumberChoice
              name="reconnectDelaySeconds"
              title={t('重试间隔', 'Retry delay')}
              values={[1, 3, 5, 10, 30, 60]}
            />
          </>
        )}
      </section>
      <section className="card pref-section">
        <Toggle
          name="syntaxHighlight"
          title={t('命令高亮', 'Command highlighting')}
          detail={t('在输入时区分命令、选项和变量。', 'Color commands, options and variables as you type.')}
        />
        {s.syntaxHighlight && (
          <div className="pref-highlights">
            <pre className="pref-code">
              <span style={{ color: color('command') }}>ls</span>{' '}
              <span style={{ color: color('option') }}>-la</span>{' '}
              <span style={{ color: color('variable') }}>$HOME</span>{' '}
              <span style={{ color: color('operator') }}>|</span>{' '}
              <span style={{ color: color('command') }}>grep</span>{' '}
              <span style={{ color: color('string') }}>"src"</span>
              {'  '}
              <span style={{ color: color('comment') }}># files</span>
            </pre>
            <div className="pref-palette">
              {Object.entries(labels).map(([token, label]) => (
                <label key={token}>
                  <input
                    type="color"
                    value={color(token)}
                    onChange={(e) =>
                      call('settings.highlight', { token, color: parseInt(e.target.value.slice(1), 16) })
                    }
                  />
                  {label}
                </label>
              ))}
            </div>
            <Button variant="ghost" onClick={() => call('settings.highlight')}>
              <RotateCcw size={14} />
              {t('恢复默认颜色', 'Reset colors')}
            </Button>
          </div>
        )}
      </section>
    </div>
  )
}

function ProxySection({ target }: { target: ProxyTarget }) {
  const s = useApp().settings
  const saved = s[target + 'Proxy']
  const hasPassword = target === 'ai' ? s.hasAiProxyPassword : s.hasSshProxyPassword
  const [custom, showCustom] = useState(saved.mode === 'custom')
  const [scheme, setScheme] = useState(saved.scheme)
  const [host, setHost] = useState<string>(saved.host ?? '')
  const [port, setPort] = useState(String(saved.port))
  const [username, setUsername] = useState<string>(saved.username ?? '')
  const [password, setPassword] = useState('')
  const [clearPassword, setClear] = useState(false)
  const [busy, setBusy] = useState('')
  const [success, setSuccess] = useState('')
  const [error, setError] = useState('')
  const [system, setSystem] = useState<string | null>()
  const canReuse =
    hasPassword &&
    saved.scheme === scheme &&
    host.trim() === saved.host &&
    Number(port) === saved.port &&
    (saved.username ?? '') === username.trim()
  const mode = custom ? 'custom' : saved.mode
  const title = target === 'ai' ? t('AI 助手代理', 'AI assistant proxy') : t('SSH 代理', 'SSH proxy')
  function refresh() {
    call('settings.systemProxy')
      .then((data) => setSystem(data[target]))
      .catch((e) => setError(message(e)))
  }
  useEffect(() => {
    if (mode === 'system') refresh()
  }, [mode])
  async function save(next: string, test = false) {
    setBusy(test ? 'test' : 'save')
    setError('')
    setSuccess('')
    try {
      await call(test ? 'settings.testProxy' : 'settings.proxy', {
        target,
        mode: next,
        scheme,
        host,
        port,
        username,
        password,
        clearPassword,
      })
      if (test) setSuccess(t('代理可用', 'Proxy reachable'))
      else {
        setPassword('')
        setClear(false)
        showCustom(next === 'custom')
        setSuccess(t('已保存', 'Saved'))
      }
    } catch (e) {
      setError(message(e))
    } finally {
      setBusy('')
    }
  }
  return (
    <section className="card pref-section">
      <Preference
        title={title}
        detail={
          target === 'ai'
            ? t('模型列表和对话请求', 'Model lists and chat requests')
            : t('终端连接和端口转发', 'Terminal sessions and port forwarding')
        }
      >
        <Select
          aria-label={title}
          value={mode}
          disabled={!!busy}
          options={[
            option('system', t('系统代理', 'System')),
            option('direct', t('直连', 'Direct')),
            option('custom', t('自定义', 'Custom')),
          ]}
          onChange={(v) => {
            setError('')
            setSuccess('')
            if (v === 'custom') showCustom(true)
            else void save(v)
          }}
        />
      </Preference>
      {mode === 'system' && (
        <div className="row pref-proxy-summary">
          <span className="muted">
            {system === undefined
              ? '…'
              : system ||
                t('未检测到系统代理，将直接连接。', 'No system proxy detected. Connecting directly.')}
          </span>
          <Button title={t('重新检测', 'Detect again')} variant="ghost" iconOnly onClick={refresh}>
            <RefreshCw size={15} />
          </Button>
        </div>
      )}
      {custom && (
        <form
          className="stack pref-proxy"
          onSubmit={(e) => {
            e.preventDefault()
            void save('custom')
          }}
          onChange={() => {
            setError('')
            setSuccess('')
          }}
        >
          <div className="pref-proxy-endpoint">
            <Field label={t('协议', 'Protocol')}>
              <Select
                value={scheme}
                onChange={setScheme}
                options={[option('http', 'HTTP'), option('socks5', 'SOCKS5')]}
              />
            </Field>
            <Field label={t('地址', 'Host')}>
              <Input
                required
                value={host}
                placeholder="127.0.0.1"
                onChange={(e) => setHost(e.target.value)}
              />
            </Field>
            <Field label={t('端口', 'Port')}>
              <Input required inputMode="numeric" value={port} onChange={(e) => setPort(e.target.value)} />
            </Field>
          </div>
          <div className="pref-pair">
            <Field label={t('用户名（可选）', 'Username (optional)')}>
              <Input value={username} onChange={(e) => setUsername(e.target.value)} />
            </Field>
            <Field label={t('密码（可选）', 'Password (optional)')}>
              <Input
                type="password"
                value={password}
                placeholder={
                  canReuse && !clearPassword ? t('留空保留已存密码', 'Leave blank to keep password') : ''
                }
                onChange={(e) => {
                  setPassword(e.target.value)
                  setClear(false)
                }}
              />
            </Field>
          </div>
          {canReuse && !password && (
            <div className="row">
              <Switch
                checked={clearPassword}
                onChange={setClear}
                aria-label={t('清除已保存的密码', 'Clear saved password')}
              />
              {t('清除已保存的密码', 'Clear saved password')}
            </div>
          )}
          {hasPassword && !canReuse && !password && (
            <span className="muted">
              {t(
                '更换地址或账号后，请重新输入代理密码。',
                'Re-enter the password for the new endpoint or account.',
              )}
            </span>
          )}
          <div className="row">
            <Button disabled={!!busy} loading={busy === 'test'} onClick={() => save('custom', true)}>
              {t('测试连接', 'Test connection')}
            </Button>
            <span className="spacer" />
            <Button variant="primary" type="submit" disabled={!!busy} loading={busy === 'save'}>
              {t('保存代理', 'Save proxy')}
            </Button>
          </div>
        </form>
      )}
      {error && (
        <div role="alert" className="pref-error">
          {error}
        </div>
      )}
      {success && (
        <div role="status" className="pref-ok">
          {success}
        </div>
      )}
    </section>
  )
}

function PasswordEntry({
  label,
  value,
  onChange,
  autoFocus = false,
}: {
  label: string
  value: string
  onChange: (s: string) => void
  autoFocus?: boolean
}) {
  const [visible, toggle] = useState(false)
  return (
    <Field label={label}>
      <div className="pref-password">
        <Input
          required
          type={visible ? 'text' : 'password'}
          autoFocus={autoFocus}
          value={value}
          onChange={(e) => onChange(e.target.value)}
        />
        <Button
          iconOnly
          variant="ghost"
          title={visible ? t('隐藏密码', 'Hide password') : t('显示密码', 'Show password')}
          onClick={() => toggle(!visible)}
        >
          {visible ? <EyeOff size={16} /> : <Eye size={16} />}
        </Button>
      </div>
    </Field>
  )
}

function PasswordDialog({ action, close }: { action: PasswordAction; close: () => void }) {
  const [current, setCurrent] = useState('')
  const [next, setNext] = useState('')
  const [confirm, setConfirm] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const title = {
    set: t('设置主密码', 'Set master password'),
    change: t('更改主密码', 'Change master password'),
    remove: t('关闭主密码', 'Remove master password'),
  }[action]
  async function submit(e: FormEvent) {
    e.preventDefault()
    if (busy) return
    if (action !== 'remove') {
      if (next.length < 8) return setError(t('主密码至少需要 8 个字符。', 'Use at least 8 characters.'))
      if (next !== confirm) return setError(t('两次输入的密码不一致。', 'The passwords do not match.'))
    }
    setError('')
    setBusy(true)
    try {
      await call('settings.password', { action, current, next })
      close()
    } catch (err) {
      setError(message(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <Dialog
      title={title}
      onClose={() => {
        if (!busy) close()
      }}
    >
      <form className="stack" onSubmit={submit}>
        {action === 'set' && (
          <div className="muted">
            {t(
              '忘记主密码将无法恢复保存的凭据和 AI 历史。',
              'If you forget this password, saved credentials and AI history cannot be recovered.',
            )}
          </div>
        )}
        {action === 'remove' && (
          <div className="muted">
            {t(
              '关闭后，应用会在本机自动解锁，闲置锁定也会关闭。',
              'The app will unlock automatically on this computer and idle locking will be disabled.',
            )}
          </div>
        )}
        {action !== 'set' && (
          <PasswordEntry
            label={t('当前主密码', 'Current master password')}
            value={current}
            onChange={setCurrent}
            autoFocus
          />
        )}
        {action !== 'remove' && (
          <>
            <PasswordEntry
              label={t('新主密码', 'New master password')}
              value={next}
              onChange={setNext}
              autoFocus={action === 'set'}
            />
            <PasswordEntry label={t('再次输入', 'Confirm password')} value={confirm} onChange={setConfirm} />
          </>
        )}
        {error && (
          <div className="pref-error" role="alert">
            {error}
          </div>
        )}
        <div className="row modal-actions">
          <Button disabled={busy} onClick={close}>
            {t('取消', 'Cancel')}
          </Button>
          <Button
            variant={action === 'remove' ? 'danger' : 'primary'}
            type="submit"
            loading={busy}
            disabled={busy}
          >
            {title}
          </Button>
        </div>
      </form>
    </Dialog>
  )
}

function Security() {
  const s = useApp().settings
  const [action, setAction] = useState<PasswordAction>()
  return (
    <section className="card pref-section">
      <Preference
        title={t('主密码', 'Master password')}
        detail={
          s.hasPassword
            ? t('启动和手动锁定后需要输入主密码。', 'Required at launch and after locking.')
            : t('凭据保存在本机保险库，启动时自动解锁。', 'The local vault unlocks automatically at launch.')
        }
      >
        <Switch
          aria-label={t('主密码', 'Master password')}
          checked={s.hasPassword}
          onChange={(v) => setAction(v ? 'set' : 'remove')}
        />
      </Preference>
      {s.hasPassword && (
        <>
          <Preference title={t('更改主密码', 'Change master password')}>
            <Button onClick={() => setAction('change')}>
              <KeyRound size={15} />
              {t('更改', 'Change')}
            </Button>
          </Preference>
          <NumberChoice
            name="autoLockMinutes"
            title={t('闲置后锁定', 'Lock when idle')}
            values={[0, 5, 15, 30, 60]}
            label={(v) => (v ? v + t(' 分钟', ' minutes') : t('从不', 'Never'))}
            detail={t(
              '锁定期间现有 SSH 会话会保持连接。',
              'Existing SSH sessions stay connected while locked.',
            )}
          />
          <Preference title={t('立即锁定', 'Lock now')}>
            <Button onClick={() => call('settings.lock')}>
              <LockKeyhole size={15} />
              {t('锁定', 'Lock')}
            </Button>
          </Preference>
        </>
      )}
      {action && <PasswordDialog action={action} close={() => setAction(undefined)} />}
    </section>
  )
}

export function LockScreen() {
  const canReset = useApp().settings.canResetVault === true
  const [password, setPassword] = useState('')
  const [reset, setReset] = useState(false)
  const [confirm, setConfirm] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  async function submit(e: FormEvent) {
    e.preventDefault()
    if (!password || busy) return
    setBusy(true)
    setError('')
    try {
      await call('settings.unlock', { password })
    } catch (err) {
      setError(message(err))
      setPassword('')
    } finally {
      setBusy(false)
    }
  }
  async function erase() {
    if (!canReset || confirm !== 'RESET' || busy) return
    setBusy(true)
    setError('')
    try {
      await call('settings.reset', { confirm })
    } catch (err) {
      setError(message(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="pref-lock">
      <form className="stack pref-lock-form" onSubmit={submit}>
        <img alt="" src={appIcon} width="72" height="72" />
        <h1>{t('解锁 UESSH', 'Unlock UESSH')}</h1>
        <PasswordEntry
          label={t('主密码', 'Master password')}
          value={password}
          onChange={setPassword}
          autoFocus
        />
        {!reset && error && (
          <div role="alert" className="pref-error">
            {error}
          </div>
        )}
        <Button
          size="md"
          type="submit"
          variant="primary"
          disabled={!password || busy}
          loading={!reset && busy}
        >
          {t('解锁', 'Unlock')}
        </Button>
        <Button
          variant="ghost"
          disabled={busy}
          onClick={() => {
            if (!canReset) {
              setError(
                t(
                  '请完全退出 UESSH，再重新打开并重置保险库。退出会断开所有会话和端口转发，未保存的内容将丢失。',
                  'Quit UESSH completely, then reopen it to reset the vault. Quitting disconnects all sessions and port forwards and discards unsaved changes.',
                ),
              )
              return
            }
            setError('')
            setReset(true)
          }}
        >
          {t('忘记主密码？', 'Forgot your password?')}
        </Button>
      </form>
      {canReset && reset && (
        <Dialog
          title={t('重置保险库？', 'Reset the vault?')}
          onClose={() => {
            if (!busy) {
              setReset(false)
              setConfirm('')
              setError('')
            }
          }}
          footer={
            <>
              <Button
                disabled={busy}
                onClick={() => {
                  setReset(false)
                  setConfirm('')
                  setError('')
                }}
              >
                {t('取消', 'Cancel')}
              </Button>
              <Button variant="danger" disabled={busy || confirm !== 'RESET'} onClick={erase}>
                {t('重置保险库', 'Reset vault')}
              </Button>
            </>
          }
        >
          <div className="stack">
            <div>
              {t(
                '主机列表将保留。保存的密码、私钥、API 密钥和 MCP 令牌将被永久删除，之前的 AI 对话也将无法读取。',
                'Hosts will be kept. Saved passwords, private keys, API keys and MCP tokens will be permanently deleted. Existing AI conversations will become unreadable.',
              )}
            </div>
            <Field label={t('输入 RESET 以确认', 'Type RESET to confirm')}>
              <Input autoFocus value={confirm} onChange={(e) => setConfirm(e.target.value)} />
            </Field>
            {error && (
              <div role="alert" className="pref-error">
                {error}
              </div>
            )}
          </div>
        </Dialog>
      )}
    </div>
  )
}

type LogData = { revision: string; path?: string; lines: { level: string; text: string }[] }
function Diagnostics() {
  const [data, setData] = useState<LogData>({ revision: '', lines: [] })
  const [filtered, filter] = useState(false)
  const [copied, setCopied] = useState(false)
  const [error, setError] = useState('')
  const box = useRef<HTMLDivElement>(null)
  const pinned = useRef(true)
  const revision = useRef('')
  const request = useRef(0)
  async function refresh() {
    const id = ++request.current
    try {
      const current = await call<LogData | null>('settings.logs', { revision: revision.current })
      if (current && request.current === id) {
        revision.current = current.revision
        setData(current)
        setError('')
      }
    } catch (e) {
      setError(message(e))
    }
  }
  useEffect(() => {
    void refresh()
    const timer = window.setInterval(refresh, 1200)
    return () => {
      window.clearInterval(timer)
      request.current++
    }
  }, [])
  useEffect(() => {
    if (!copied) return
    const timer = window.setTimeout(() => setCopied(false), 1800)
    return () => window.clearTimeout(timer)
  }, [copied])
  useLayoutEffect(() => {
    if (pinned.current && box.current) box.current.scrollTop = box.current.scrollHeight
  }, [data, filtered])
  const lines = filtered ? data.lines.filter((line) => line.level !== 'info') : data.lines
  return (
    <div className="stack">
      <section className="card pref-section">
        <Preference
          title={t('应用日志', 'Application log')}
          detail={t('只显示警告和错误', 'Only show warnings and errors')}
        >
          <Switch
            checked={filtered}
            onChange={filter}
            aria-label={t('只显示警告和错误', 'Only show warnings and errors')}
          />
        </Preference>
        {lines.length === 0 ? (
          <Empty title={t('暂无日志', 'No log entries')} />
        ) : (
          <div
            className="pref-log"
            ref={box}
            onScroll={(e) => {
              const el = e.currentTarget
              pinned.current = el.scrollHeight - el.scrollTop - el.clientHeight < 24
            }}
          >
            {lines.map((line, i) => (
              <div key={i} className={'pref-log-' + line.level}>
                {line.text}
              </div>
            ))}
          </div>
        )}
        <div className="row pref-log-actions">
          <span className="muted">{lines.length + t(' 条记录', ' entries')}</span>
          <span className="spacer" />
          <Button
            disabled={!data.lines.length}
            variant="ghost"
            onClick={async () => {
              await call('settings.clearLogs')
              await refresh()
            }}
          >
            <Trash2 size={15} />
            {t('清空视图', 'Clear view')}
          </Button>
          <Button
            disabled={!data.lines.length}
            onClick={async () => {
              try {
                await call('settings.copyLogs')
                setCopied(true)
              } catch (e) {
                setError(message(e))
              }
            }}
          >
            {copied ? <Check size={15} /> : <Copy size={15} />}
            {copied ? t('已复制', 'Copied') : t('复制全部', 'Copy all')}
          </Button>
        </div>
        {data.path && <div className="pref-path muted">{data.path}</div>}
        {error && (
          <div role="alert" className="pref-error">
            {error}
          </div>
        )}
      </section>
    </div>
  )
}

function About() {
  const [version, setVersion] = useState('')
  const [checking, setChecking] = useState(false)
  const [latest, setLatest] = useState(false)
  const [error, setError] = useState('')
  useEffect(() => {
    call<string>('settings.version')
      .then(setVersion)
      .catch((e) => setError(message(e)))
  }, [])
  async function check() {
    setChecking(true)
    setLatest(false)
    setError('')
    try {
      const result = await call<boolean | null>('settings.check', { manual: true })
      if (result === false) setLatest(true)
    } catch (e) {
      setError(message(e))
    } finally {
      setChecking(false)
    }
  }
  return (
    <section className="pref-about">
      <img src={appIcon} width="100" height="100" alt="" />
      <h2>UESSH</h2>
      <div className="muted">{version && 'v' + version}</div>
      <Button disabled={checking} loading={checking} onClick={check}>
        <RefreshCw size={15} />
        {checking ? t('正在检查…', 'Checking…') : t('检查更新', 'Check for updates')}
      </Button>
      {latest && (
        <div role="status" className="pref-ok">
          {t('已是最新版本。', 'UESSH is up to date.')}
        </div>
      )}
      {error && (
        <div role="alert" className="pref-error">
          {error}
        </div>
      )}
    </section>
  )
}

export function UpdateDialog() {
  const state = useApp()
  const update = state.settings?.update
  const automatic = state.settings?.autoCheckUpdates && !state.locked
  useEffect(() => {
    if (!automatic) return
    const timer = window.setTimeout(() => {
      void call('settings.check', { manual: false }).catch(() => {})
    }, 3000)
    return () => window.clearTimeout(timer)
  }, [automatic])
  if (!update || state.locked || state.prompt) return null
  const { phase, target, latest, current, error, fraction, size } = update
  const installable = target === 'supported'
  const labels: Record<string, string> = {
    resolving: t('正在获取安装包信息…', 'Locating the package…'),
    downloading: t('正在下载', 'Downloading') + ' ' + size,
    verifying: t('正在校验安装包…', 'Verifying the package…'),
    extracting: t('正在解压…', 'Extracting files…'),
    installing: t('正在安装并重启…', 'Installing and restarting…'),
  }
  function choose(action: string) {
    return call('settings.update', { action, version: latest })
  }
  return (
    <Dialog
      title={t('发现新版本', 'Update available') + ' · v' + latest}
      onClose={() => {
        if (!phase) void choose('later')
      }}
      footer={
        phase ? (
          <Button disabled={phase === 'installing'} onClick={() => call('settings.cancelUpdate')}>
            {t('取消', 'Cancel')}
          </Button>
        ) : (
          <>
            <Button variant="ghost" onClick={() => choose('ignore')}>
              {t('跳过此版本', 'Skip version')}
            </Button>
            <span className="spacer" />
            <Button onClick={() => choose('later')}>{t('稍后', 'Later')}</Button>
            {installable ? (
              <Button variant="primary" onClick={() => choose('install')}>
                <Download size={15} />
                {error ? t('重试', 'Retry') : t('更新并重启', 'Update and restart')}
              </Button>
            ) : (
              <Button variant="primary" onClick={() => choose('open')}>
                {t('前往下载', 'Download')}
                <ArrowUpRight size={15} />
              </Button>
            )}
          </>
        )
      }
    >
      {phase ? (
        <div className="pref-updating">
          {typeof fraction === 'number' ? (
            <Progress value={fraction * 100} label={labels[phase]} showValue />
          ) : (
            <div className="row" role="status">
              <RefreshCw size={16} className="pref-spinner" />
              {labels[phase]}
            </div>
          )}
        </div>
      ) : (
        <div className="stack">
          <div className="muted">{t('当前版本', 'Current version') + ' · v' + current}</div>
          {installable && (
            <div>
              {t(
                '更新会重启 UESSH 并断开连接。请先保存编辑内容，并等待文件传输完成。',
                'Updating restarts UESSH and disconnects sessions. Save your edits and finish any transfers first.',
              )}
            </div>
          )}
          {target === 'readOnlyVolume' && (
            <div>
              {t(
                '请先将 UESSH 移至“应用程序”文件夹，再从那里打开。',
                'Move UESSH to Applications and open it from there to enable in-place updates.',
              )}
            </div>
          )}
          {error && (
            <div role="alert" className="pref-error">
              {error}
            </div>
          )}
          {installable && (
            <div>
              <Button variant="ghost" onClick={() => choose('open')}>
                GitHub Releases
                <ArrowUpRight size={16} />
              </Button>
            </div>
          )}
        </div>
      )}
    </Dialog>
  )
}

function Category({ section }: { section: Section }) {
  const s = useApp().settings
  switch (section) {
    case 'general':
      return (
        <section className="card pref-section">
          <Toggle
            name="runInBackground"
            title={t('后台运行', 'Run in background')}
            detail={t(
              '关闭窗口时保持连接。从菜单栏或系统托盘重新打开。',
              'Keep sessions alive when closing the window. Reopen from the menu bar or system tray.',
            )}
          />
          <Toggle
            name="autoCheckUpdates"
            title={t('自动检查更新', 'Check for updates automatically')}
            detail={t('启动时从 GitHub 获取最新版本信息。', 'Check GitHub for new releases at startup.')}
          />
        </section>
      )
    case 'appearance':
      return <Appearance />
    case 'reachability':
      return (
        <section className="card pref-section">
          <NumberChoice
            name="checkIntervalSeconds"
            title={t('检测间隔', 'Check interval')}
            values={[0, 10, 15, 30, 60, 120, 300]}
            detail={t(
              '定期检测并更新主机列表中的在线状态。',
              'Periodically refresh the availability of saved hosts.',
            )}
          />
          {s.checkIntervalSeconds > 0 && (
            <Preference
              title={t('检测方式', 'Check method')}
              detail={
                s.checkMethod === 'ping'
                  ? t('发送 ICMP 回显请求。', 'Send ICMP echo requests.')
                  : t('尝试连接主机的 SSH 端口。', 'Attempt a TCP connection to the SSH port.')
              }
            >
              <Select
                aria-label={t('检测方式', 'Check method')}
                value={s.checkMethod}
                onChange={(v) => set('checkMethod', v)}
                options={[option('ping', 'Ping'), option('sshPort', t('SSH 端口', 'SSH port'))]}
              />
            </Preference>
          )}
        </section>
      )
    case 'ssh':
      return <TerminalSettings />
    case 'proxy':
      return (
        <div className="stack">
          <ProxySection target="ai" />
          <ProxySection target="ssh" />
        </div>
      )
    case 'ai':
      return <AiSettings />
    case 'mcp':
      return <McpSettings />
    case 'security':
      return <Security />
    case 'logs':
      return <Diagnostics />
    case 'about':
      return <About />
  }
}

export function Settings() {
  const [section, select] = useState<Section>('general')
  const [, Icon, zh, en] = sections.find(([key]) => key === section)!
  return (
    <div className="pref-layout">
      <nav className="pref-nav" aria-label={t('设置', 'Settings')}>
        <h2>{t('设置', 'Settings')}</h2>
        {sections.map(([key, ItemIcon, cn, label]) => (
          <button key={key} onClick={() => select(key)} aria-current={section === key ? 'page' : undefined}>
            <ItemIcon size={16} />
            {t(cn, label)}
          </button>
        ))}
      </nav>
      <div key={section} className="page pref-content">
        <div className="pref-body">
          <header className="page-head">
            <h2 className="row">
              <Icon size={19} />
              {t(zh, en)}
            </h2>
          </header>
          <Category section={section} />
        </div>
      </div>
    </div>
  )
}
