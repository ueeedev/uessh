import { memo, useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react'
import type { ReactNode } from 'react'
import {
  ArrowUp,
  Check,
  ChevronLeft,
  CircleAlert,
  ClipboardPaste,
  Copy,
  ExternalLink,
  Eye,
  EyeOff,
  FileCode2,
  FileUp,
  History,
  KeyRound,
  LoaderCircle,
  Pencil,
  Play,
  Plus,
  RefreshCw,
  Settings2,
  Square,
  SquareTerminal,
  Trash2,
  WandSparkles,
  X,
} from 'lucide-react'
import Markdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import { EditorView, keymap } from '@codemirror/view'
import { Compartment, EditorState } from '@codemirror/state'
import { basicSetup } from 'codemirror'
import { indentWithTab } from '@codemirror/commands'
import { StreamLanguage, syntaxHighlighting } from '@codemirror/language'
import { classHighlighter } from '@lezer/highlight'
import { python } from '@codemirror/lang-python'
import { javascript } from '@codemirror/lang-javascript'
import { shell } from '@codemirror/legacy-modes/mode/shell'
import { powerShell } from '@codemirror/legacy-modes/mode/powershell'
import { useApp, call, t } from './bridge'
import { Button, Input, Switch, Select, Dialog, Field, Empty } from './ui'
import './assistant.css'

type Provider = {
  id: string
  name?: string
  label: string
  protocol: string
  vendor: string
  baseUrl?: string
  defaultUrl: string
  keyUrl: string
  ready: boolean
  extraModels?: string[]
}
type Tool = {
  id: string
  command: string
  host: string
  state: string
  purpose?: string
  readOnly: boolean
  output?: string
  exitCode?: number
  hidden: boolean
}
type Message = {
  user: boolean
  text: string
  reasoning?: string
  model?: string
  error?: string
  notice?: string
  streaming: boolean
  withTerminal?: boolean
  tools: Tool[]
}
type Conversation = {
  id: string
  hostId: string
  title: string
  hostName: string
  updatedAt: string
  model?: string
}
type Draft = { name: string; language: string; description: string; group: string; content: string }
type Snippet = Draft & { id: string; vars: string[] }
type AssistantState = {
  mcp: {
    running: boolean
    enabled: boolean
    mode: string
    hasToken: boolean
    port: number
    endpoint: string
    sse: string
    error?: string
  }
  editors: { id: string; dirty: boolean; title: string; snippetId?: string }[]
  snippets: Snippet[]
  snippetsLoading?: boolean
  snippetsError?: boolean
  providers: Provider[]
  mode: string
  busy: boolean
  attach: boolean
  selected?: string
  providerId?: string
  sessionId?: string
  connected: boolean
  host?: string
  hostId?: string
  history: Conversation[]
  messages: Message[]
  conversation?: string
}

function useAssistant() {
  return useApp().assistant as AssistantState
}

function action<T = unknown>(name: string, args?: Record<string, unknown>) {
  return call<T>('assistant.' + name, args)
}

function Icon({
  label,
  children,
  click,
  disabled,
}: {
  label: string
  children: ReactNode
  click: () => void
  disabled?: boolean
}) {
  return (
    <Button
      variant="ghost"
      type="button"
      className="icon"
      iconOnly
      title={label}
      aria-label={label}
      disabled={disabled}
      onClick={click}
    >
      {children}
    </Button>
  )
}

function CopyButton({ text, method = 'copy' }: { text?: string; method?: string }) {
  const [copied, setCopied] = useState(false)
  useEffect(() => {
    if (!copied) return
    const timer = window.setTimeout(() => setCopied(false), 1500)
    return () => window.clearTimeout(timer)
  }, [copied])
  return (
    <Icon
      label={copied ? t('已复制', 'Copied') : t('复制', 'Copy')}
      click={async () => {
        await action(method, { text })
        setCopied(true)
      }}
    >
      {copied ? <Check size={16} /> : <Copy size={16} />}
    </Icon>
  )
}

function Confirm({
  title,
  children,
  cancel,
  accept,
  label,
  danger = true,
}: {
  title: string
  children: ReactNode
  cancel: () => void
  accept: () => unknown
  label: string
  danger?: boolean
}) {
  return (
    <Dialog
      title={title}
      onClose={cancel}
      footer={
        <>
          <Button variant="secondary" onClick={cancel}>
            {t('取消', 'Cancel')}
          </Button>
          <Button variant={danger ? 'danger' : 'primary'} onClick={accept}>
            {label}
          </Button>
        </>
      }
    >
      <div className="as-stack">{children}</div>
    </Dialog>
  )
}

function ApprovalMode({ mcp = false }: { mcp?: boolean }) {
  const state = useAssistant()
  const mode = mcp ? state.mcp.mode : state.mode
  const [ask, setAsk] = useState(false)
  const save = (value: string) => action(mcp ? 'mcpSettings' : 'aiMode', { mode: value })
  const modes = [
    ...(mcp ? [] : [{ value: 'off', label: t('仅聊天', 'Chat only') }]),
    { value: 'askAll', label: t('每次询问', 'Always ask') },
    {
      value: mcp ? 'readOnlyAuto' : 'autoReadOnly',
      label: t('自动允许只读命令', 'Allow read-only commands'),
    },
    { value: 'allowAll', label: t('全部允许', 'Allow all') },
  ]
  return (
    <div className="as-setting">
      <div>
        <h3>{t('操作审批', 'Tool permissions')}</h3>
        <div className={mode === 'allowAll' ? 'as-error' : 'muted'}>
          {mode === 'off'
            ? t('助手不能调用工具。', 'Tools are disabled.')
            : mode === 'askAll'
              ? t('读取终端和执行命令前先征得同意。', 'Ask before reading the terminal or running commands.')
              : mode === 'allowAll'
                ? t(
                    '命令可直接修改文件或系统。',
                    'Commands can change files or system settings without approval.',
                  )
                : t(
                    '允许读取终端。无法确认只读的命令需审批。',
                    'Terminal reading is allowed. Other commands need approval unless classified as read-only.',
                  )}
        </div>
      </div>
      <Select
        aria-label={t('操作审批', 'Tool permissions')}
        value={mode}
        options={modes}
        onChange={(v) => (v === 'allowAll' ? setAsk(true) : void save(v))}
      />
      {ask && (
        <Confirm
          title={t('允许所有操作？', 'Allow all operations?')}
          label={t('全部允许', 'Allow all')}
          cancel={() => setAsk(false)}
          accept={async () => {
            await save('allowAll')
            setAsk(false)
          }}
        >
          {mcp
            ? t(
                '持有令牌的客户端将能直接修改主机、运行命令和读取终端。',
                'Clients with the token will be able to edit hosts, run commands and read terminals without confirmation.',
              )
            : t(
                '助手将可以在当前账户权限范围内直接修改或删除数据，包含本地终端。',
                'The assistant will be able to modify or delete data with your account permissions, including on local terminals.',
              )}
        </Confirm>
      )}
    </div>
  )
}

function ProviderForm({ provider: p, close }: { provider: Provider; close: () => void }) {
  const [name, setName] = useState(p.name ?? '')
  const [key, setKey] = useState('')
  const [show, setShow] = useState(false)
  const [baseUrl, setBase] = useState(p.baseUrl ?? '')
  const [protocol, setProtocol] = useState(p.protocol)
  const [models, setModels] = useState(p.extraModels?.join(', ') ?? '')
  const [busy, setBusy] = useState('')
  const [error, setError] = useState('')
  const [result, setResult] = useState('')
  const [remove, setRemove] = useState(false)
  const custom = p.vendor === 'custom'
  const valid = (p.ready || !!key.trim()) && (!custom || (!!name.trim() && !!baseUrl.trim()))
  async function submit(method: string) {
    if (busy) return
    setBusy(method)
    setError('')
    setResult('')
    try {
      const found = await action<string[]>(method, { id: p.id, name, key, baseUrl, protocol, models })
      if (method === 'testProvider') {
        setResult(t('已连接，可用模型 ', 'Available models · ') + found.length)
      } else close()
    } catch (error) {
      setError(String(error))
    } finally {
      setBusy('')
      setRemove(false)
    }
  }
  return (
    <Dialog
      title={p.label || t('添加自定义服务商', 'Add custom provider')}
      onClose={close}
      footer={
        <>
          {(p.ready || (p.id && custom)) && (
            <Icon label={t('移除', 'Remove')} click={() => setRemove(true)}>
              <Trash2 size={16} />
            </Icon>
          )}
          <div className="spacer" />
          <Button variant="secondary" disabled={!!busy || !valid} onClick={() => submit('testProvider')}>
            {busy === 'testProvider' ? t('连接中…', 'Connecting…') : t('测试连接', 'Test connection')}
          </Button>
          <Button variant="primary" disabled={!!busy || !valid} onClick={() => submit('saveProvider')}>
            {t('保存', 'Save')}
          </Button>
        </>
      }
    >
      <div className="as-stack">
        {custom && (
          <>
            <Field label={t('服务商名称', 'Provider name')}>
              <Input value={name} onChange={(e) => setName(e.target.value)} />
            </Field>
            <Field label={t('接口协议', 'API format')}>
              <Select
                value={protocol}
                onChange={setProtocol}
                options={[
                  { value: 'openai', label: 'OpenAI Chat Completions' },
                  { value: 'anthropic', label: 'Anthropic Messages' },
                ]}
              />
            </Field>
          </>
        )}
        <Field label="API Key">
          <div className="row">
            <Input
              type={show ? 'text' : 'password'}
              autoComplete="off"
              value={key}
              placeholder={p.ready ? t('留空保留已有密钥', 'Leave blank to keep the saved key') : 'API Key'}
              onChange={(e) => setKey(e.target.value)}
            />
            <Icon label={t('显示或隐藏密钥', 'Show or hide key')} click={() => setShow(!show)}>
              {show ? <EyeOff size={16} /> : <Eye size={16} />}
            </Icon>
          </div>
        </Field>
        {p.keyUrl && (
          <button type="button" className="as-link" onClick={() => action('openUrl', { url: p.keyUrl })}>
            {t('获取密钥', 'Get API key')} <ExternalLink size={13} />
          </button>
        )}
        <Field label={t('接口地址', 'Base URL')}>
          <Input
            value={baseUrl}
            placeholder={p.defaultUrl || 'https://example.com/v1'}
            onChange={(e) => setBase(e.target.value)}
          />
        </Field>
        {p.ready && baseUrl.trim() !== (p.baseUrl ?? '') && !key.trim() && (
          <div className="as-error">
            {t(
              '测试或调用时，已有密钥将发送到新地址。',
              'Testing or using this provider sends the saved key to the new URL.',
            )}
          </div>
        )}
        <Field label={t('附加模型 ID', 'Additional model IDs')}>
          <Input
            placeholder={t('使用逗号分隔', 'Separate IDs with commas')}
            value={models}
            onChange={(e) => setModels(e.target.value)}
          />
        </Field>
        {result && (
          <span className="as-ok" role="status">
            {result}
          </span>
        )}
        {error && (
          <span className="as-error" role="alert">
            {error}
          </span>
        )}
      </div>
      {remove && (
        <Confirm
          title={t('移除服务商？', 'Remove provider?')}
          cancel={() => setRemove(false)}
          accept={() => submit('removeProvider')}
          label={t('移除', 'Remove')}
        >
          {t(
            '本机保存的 API Key 和该服务商的设置将被删除。',
            'This removes the saved API key and provider settings.',
          )}
        </Confirm>
      )}
    </Dialog>
  )
}

export function AiSettings() {
  const state = useAssistant()
  const [edited, edit] = useState<Provider>()
  const [clear, setClear] = useState(false)
  return (
    <div className="as-stack">
      <section className="card as-settings">
        <div className="as-setting">
          <h3>{t('模型服务商', 'Model providers')}</h3>
          <Button
            variant="secondary"
            onClick={() =>
              edit({
                id: '',
                label: '',
                vendor: 'custom',
                protocol: 'openai',
                defaultUrl: '',
                keyUrl: '',
                ready: false,
              })
            }
          >
            <Plus size={15} />
            {t('自定义服务商', 'Custom provider')}
          </Button>
        </div>
        {state.providers.map((p) => (
          <div className="as-setting" key={p.id}>
            <div className="row">
              <KeyRound size={16} />
              <div>
                {p.label}
                <div className="muted as-break">{p.baseUrl || p.defaultUrl}</div>
              </div>
            </div>
            <div className="row">
              {p.ready && <Check size={16} className="as-ok" />}
              <Button variant={p.ready ? 'ghost' : 'secondary'} onClick={() => edit(p)}>
                {p.ready ? t('编辑', 'Edit') : t('配置', 'Configure')}
              </Button>
            </div>
          </div>
        ))}
        <div className="as-setting muted">
          {t('API Key 会加密保存在本机保险库中。', 'API keys are encrypted in the local vault.')}
        </div>
      </section>
      <section className="card as-settings">
        <ApprovalMode />
        <div className="as-setting">
          <div>
            <h3>{t('对话历史', 'Chat history')}</h3>
            <span className="muted">
              {t(
                '最近 200 条对话加密存储在本机。',
                'Up to 200 conversations stored locally with encryption.',
              )}
            </span>
          </div>
          <Button variant="danger" disabled={!state.history.length} onClick={() => setClear(true)}>
            {t('清空历史', 'Clear history')}
          </Button>
        </div>
      </section>
      {edited && <ProviderForm provider={edited} close={() => edit(undefined)} />}
      {clear && (
        <Confirm
          title={t('清空所有历史记录？', 'Clear all history?')}
          label={t('清空', 'Clear')}
          cancel={() => setClear(false)}
          accept={async () => {
            await action('clearHistory')
            setClear(false)
          }}
        >
          {t(
            '此操作无法撤销。当前打开的对话仍保留在会话中。',
            'This cannot be undone. Open conversations remain in their sessions.',
          )}
        </Confirm>
      )}
    </div>
  )
}

export function McpSettings() {
  const { mcp } = useAssistant()
  const [port, setPort] = useState(String(mcp.port))
  const [token, setToken] = useState('')
  const [reset, setReset] = useState(false)
  const [copied, setCopied] = useState(false)
  const valid = /^\d+$/.test(port) && +port >= 1024 && +port <= 65535
  useEffect(() => {
    setPort(String(mcp.port))
  }, [mcp.port])
  useEffect(() => {
    if (!token) return
    const timer = window.setTimeout(() => setToken(''), 30000)
    return () => window.clearTimeout(timer)
  }, [token])
  useEffect(() => {
    if (!copied) return
    const timer = window.setTimeout(() => setCopied(false), 2000)
    return () => window.clearTimeout(timer)
  }, [copied])
  return (
    <div className="as-stack">
      <section className="card as-settings">
        <div className="as-setting">
          <div>
            <h3>{t('本机 MCP 服务', 'Local MCP server')}</h3>
            <span role="status" className={mcp.error ? 'as-error' : mcp.running ? 'as-ok' : 'muted'}>
              {mcp.error || (mcp.running ? t('正在运行', 'Running') : t('已停止', 'Stopped'))}
            </span>
          </div>
          <Switch
            aria-label={t('本机 MCP 服务', 'Local MCP server')}
            checked={mcp.enabled}
            onChange={(enabled) => action('mcpSettings', { enabled })}
          />
        </div>
        <div className="as-setting">
          <div>
            <h3>{t('监听端口', 'Listening port')}</h3>
            <div className={valid ? 'muted' : 'as-error'}>
              {t('仅监听本机，端口范围 1024 至 65535', 'Loopback only, ports 1024 to 65535')}
            </div>
          </div>
          <div className="row">
            <div style={{ width: 112 }}>
              <Input
                aria-label={t('端口', 'Port')}
                value={port}
                inputMode="numeric"
                onChange={(e) => setPort(e.target.value)}
              />
            </div>
            <Button
              variant="secondary"
              disabled={!valid || +port === mcp.port}
              onClick={() => action('mcpSettings', { port: +port })}
            >
              {t('应用', 'Apply')}
            </Button>
          </div>
        </div>
        <ApprovalMode mcp />
      </section>
      <section className="card as-settings">
        <div className="as-setting">
          <h3>{t('客户端连接', 'Client connection')}</h3>
          <Button
            variant="secondary"
            disabled={!mcp.hasToken}
            onClick={async () => {
              await action('copyConfig')
              setCopied(true)
            }}
          >
            {copied ? <Check size={16} /> : <Copy size={16} />}
            {copied ? t('已复制', 'Copied') : t('复制 MCP 配置', 'Copy MCP config')}
          </Button>
        </div>
        {[
          ['Streamable HTTP', mcp.endpoint],
          ['SSE', mcp.sse],
        ].map(([name, url]) => (
          <div className="as-setting" key={name}>
            <span>{name}</span>
            <div className="row">
              <code>{url}</code>
              <CopyButton text={url} />
            </div>
          </div>
        ))}
        <div className="as-setting">
          <span>{t('访问令牌', 'Bearer token')}</span>
          {mcp.hasToken ? (
            <div className="row">
              <code className="as-break">{token || '••••••••••••••••'}</code>
              <Icon
                label={t('显示或隐藏令牌', 'Show or hide token')}
                click={async () => setToken(token ? '' : await action<string>('token'))}
              >
                {token ? <EyeOff size={16} /> : <Eye size={16} />}
              </Icon>
              <CopyButton method="copyToken" />
              <Icon label={t('重置令牌', 'Reset token')} click={() => setReset(true)}>
                <RefreshCw size={16} />
              </Icon>
            </div>
          ) : (
            <span className="muted">{t('服务启用后生成', 'Generated when enabled')}</span>
          )}
        </div>
        <div className="as-setting muted">
          {t(
            '配置包含访问令牌。仅与受信任的本机客户端共享。锁定保险库将暂停服务。',
            'The configuration includes the token. Share only with trusted local clients. Locking the vault suspends the server.',
          )}
        </div>
      </section>
      {reset && (
        <Confirm
          title={t('重置访问令牌？', 'Reset token?')}
          cancel={() => setReset(false)}
          label={t('重置', 'Reset')}
          accept={async () => {
            await action('resetToken')
            setToken('')
            setReset(false)
          }}
        >
          {t(
            '旧令牌将立即失效，需要更新所有客户端的配置。',
            'The current token will stop working. Reconfigure all clients after resetting.',
          )}
        </Confirm>
      )}
    </div>
  )
}

export function AssistantPrompt({
  kind,
  data,
  respond,
}: {
  kind: string
  data: Record<string, any>
  respond: (answer: boolean) => void
}) {
  const titles: Record<string, string> = {
    command: t('允许执行命令？', 'Allow command?'),
    open: t('允许打开终端？', 'Open terminal?'),
    read: t('允许读取终端？', 'Share terminal output?'),
    add: t('允许添加主机？', 'Add host?'),
    update: t('允许修改主机？', 'Update host?'),
  }
  const labels: Record<string, string> = {
    label: t('名称', 'Name'),
    address: t('地址', 'Address'),
    port: t('端口', 'Port'),
    username: t('用户名', 'Username'),
    authMethod: t('认证方式', 'Authentication'),
    group: t('分组', 'Group'),
    keyId: t('密钥', 'Key'),
    password: t('密码', 'Password'),
    privateKey: t('私钥', 'Private key'),
    passphrase: t('口令', 'Passphrase'),
  }
  const discard = kind === 'assistant.discard'
  const paste = kind === 'assistant.paste'
  const title = discard
    ? t('放弃更改？', 'Discard changes?')
    : paste
      ? t('确认粘贴？', 'Confirm paste?')
      : 'MCP · ' + titles[data.type]
  return (
    <Dialog
      title={title}
      onClose={() => respond(false)}
      footer={
        <>
          <Button variant="secondary" onClick={() => respond(false)}>
            {discard ? t('继续编辑', 'Keep editing') : paste ? t('取消', 'Cancel') : t('拒绝', 'Deny')}
          </Button>
          <Button
            variant={discard || paste || data.clear || data.readOnly === false ? 'danger' : 'primary'}
            onClick={() => respond(true)}
          >
            {discard ? t('放弃更改', 'Discard') : paste ? t('仍然粘贴', 'Paste anyway') : t('允许', 'Allow')}
          </Button>
        </>
      }
    >
      <div className="as-stack">
        {discard ? (
          <span>
            {data.file} · {t('未保存的内容将丢失。', 'Unsaved edits will be lost.')}
          </span>
        ) : (
          <div className="row as-break">
            <SquareTerminal size={17} />
            {data.host}
          </div>
        )}
        {data.purpose && <span className="as-break">{data.purpose}</span>}
        {data.type === 'read' && (
          <span>
            {t('将向客户端发送终端最近的 ', 'Share the last ')}
            {data.lines}
            {t(' 行内容。', ' lines with this client.')}
          </span>
        )}
        {data.target && (
          <div className="card as-stack">
            <code className="as-break">{data.target}</code>
            <span>
              {data.auth === 'key' ? labels.privateKey : labels.password}
              {data.group ? ' · ' + data.group : ''}
            </span>
            {!!data.fields?.length && (
              <span>
                {t('变更项', 'Changed fields')} · {data.fields.map((k: string) => labels[k]).join(' · ')}
              </span>
            )}
            {data.credentials && <span>{t('包含凭据更新。', 'Includes credential updates.')}</span>}
            {data.clear && (
              <span className="as-error">{t('将清除已有凭据。', 'Saved credentials will be cleared.')}</span>
            )}
          </div>
        )}
        {paste && data.lines > 1 && (
          <div className="as-error">
            {t('粘贴多行内容可能立即执行命令。', 'Pasting multiple lines may execute commands immediately.')}
          </div>
        )}
        {data.command && <pre className="as-command">{data.command}</pre>}
        {data.hidden && <HiddenWarning />}
      </div>
    </Dialog>
  )
}

function HiddenWarning() {
  return (
    <span className="as-error">
      {t('包含隐藏字符，已用 Unicode 编码标出。', 'Hidden characters are displayed as Unicode codes.')}
    </span>
  )
}

type ChatAction = (action: string, data?: Record<string, unknown>) => Promise<unknown>

function ToolRequest({ tool, send }: { tool: Tool; send: ChatAction }) {
  const statuses: Record<string, string> = {
    waiting: t('等待批准', 'Waiting for approval'),
    running: t('执行中', 'Running'),
    done: t('已完成', 'Completed'),
    denied: t('已拒绝', 'Denied'),
    failed: t('失败', 'Failed'),
  }
  return (
    <div className="as-tool">
      <div className="row">
        <SquareTerminal size={15} />
        <span>{statuses[tool.state]}</span>
        <span className="spacer" />
        {tool.exitCode != null && <code>exit {tool.exitCode}</code>}
      </div>
      <div className="muted as-break">{tool.host}</div>
      {tool.purpose && <div>{tool.purpose}</div>}
      <pre className="as-command">{tool.command}</pre>
      {tool.hidden && <HiddenWarning />}
      {tool.state === 'waiting' && (
        <div className="row">
          <Button variant="secondary" onClick={() => send('deny', { id: tool.id })}>
            {t('拒绝', 'Deny')}
          </Button>
          <Button
            variant={tool.readOnly ? 'primary' : 'danger'}
            onClick={() => send('approve', { id: tool.id })}
          >
            {t('允许', 'Allow')}
          </Button>
        </div>
      )}
      {tool.output && (
        <details>
          <summary>{t('输出', 'Output')}</summary>
          <pre className="as-command">{tool.output}</pre>
        </details>
      )}
    </div>
  )
}

const ChatReply = memo(
  function Reply({
    message,
    send,
    connected,
  }: {
    message: Message
    send: ChatAction
    connected: boolean
    locale: string
  }) {
    const [url, setUrl] = useState('')
    const notice: Record<string, string> = {
      refused: t('模型拒绝了这次请求。', 'The model declined this request.'),
      truncated: t('模型回复已截断。', 'The response was truncated.'),
      stepLimit: t('已达到工具调用轮次上限。', 'The tool round limit was reached.'),
    }
    if (message.user)
      return (
        <div className="as-question">
          {message.withTerminal && (
            <div className="row muted">
              <SquareTerminal size={14} />
              {t('已附终端输出', 'Terminal attached')}
            </div>
          )}
          {message.text}
        </div>
      )
    return (
      <div className="as-answer">
        <div className="row muted">
          <WandSparkles size={14} />
          {message.model}
          <span className="spacer" />
          {!!message.text && <CopyButton text={message.text} />}
        </div>
        {message.reasoning && (
          <details>
            <summary>{t('思考过程', 'Reasoning')}</summary>
            <div className="as-reason">{message.reasoning}</div>
          </details>
        )}
        <Markdown
          remarkPlugins={[remarkGfm]}
          skipHtml
          components={{
            img: ({ alt }) => <span>{alt}</span>,
            a: ({ href, children }) =>
              href && /^https?:\/\//i.test(href) ? (
                <button className="as-link" title={href} onClick={() => setUrl(href)}>
                  {children}
                </button>
              ) : (
                <span>{children}</span>
              ),
            table: ({ children }) => (
              <div className="as-table">
                <table>{children}</table>
              </div>
            ),
            pre: ({ node, children }) => {
              const codeNode = node?.children[0]
              if (codeNode?.type !== 'element' || codeNode.children[0]?.type !== 'text')
                return <pre>{children}</pre>
              const code = codeNode.children[0].value.replace(/\n$/, '')
              const lang = String(codeNode.properties.className || '').replace(/^language-/, '')
              return (
                <div className="as-code">
                  <div className="row">
                    <span className="muted">{lang || t('代码', 'Code')}</span>
                    <span className="spacer" />
                    <CopyButton text={code} />
                    <Icon
                      label={t('粘贴到终端', 'Paste to terminal')}
                      disabled={!connected}
                      click={() => send('paste', { text: code })}
                    >
                      <ClipboardPaste size={15} />
                    </Icon>
                  </div>
                  <pre>{children}</pre>
                </div>
              )
            },
          }}
        >
          {message.text}
        </Markdown>
        {message.tools.map((tool) => (
          <ToolRequest key={tool.id} tool={tool} send={send} />
        ))}
        {message.streaming && (
          <span className="as-loading">
            <LoaderCircle size={14} />
            {t('回答中…', 'Responding…')}
          </span>
        )}
        {message.notice && <div className="muted">{notice[message.notice]}</div>}
        {message.error && (
          <div className="as-error" role="alert">
            {message.error}
          </div>
        )}
        {url && (
          <Confirm
            title={t('在浏览器中打开链接？', 'Open link in browser?')}
            label={t('打开', 'Open')}
            danger={false}
            cancel={() => setUrl('')}
            accept={() => {
              void action('openUrl', { url })
              setUrl('')
            }}
          >
            <span className="as-break">{url}</span>
          </Confirm>
        )}
      </div>
    )
  },
  (prev, next) =>
    prev.connected === next.connected &&
    prev.send === next.send &&
    prev.locale === next.locale &&
    JSON.stringify(prev.message) === JSON.stringify(next.message),
)

type Model = { providerId: string; model: string }
function modelOption(p: Provider, model: string) {
  return { value: JSON.stringify({ providerId: p.id, model }), label: p.label + ' · ' + model }
}

export function AiPanel({ sessionId }: { sessionId: string }) {
  return <Chat key={sessionId} sessionId={sessionId} />
}

function Chat({ sessionId }: { sessionId: string }) {
  const { assistant, locale } = useApp()
  const state = assistant as AssistantState
  const [history, setHistory] = useState(false)
  const [settings, setSettings] = useState(false)
  const [deleteId, setDelete] = useState('')
  const [text, setText] = useState('')
  const [error, setError] = useState('')
  const [models, setModels] = useState<{ value: string; label: string }[]>([])
  const [loading, setLoading] = useState(false)
  const [reload, setReload] = useState(0)
  const [sending, setSending] = useState(false)
  const scroll = useRef<HTMLDivElement>(null)
  const sticky = useRef(true)
  const same = state.sessionId === sessionId
  const messages = same ? (state.messages ?? []) : []
  const readyKey = JSON.stringify(state.providers.filter((p) => p.ready))
  const busy = state.busy || sending
  const provider = state.providers.find((p) => p.ready && p.id === state.providerId)
  const selected = provider && state.selected ? modelOption(provider, state.selected) : undefined
  const choices =
    selected && !models.some((item) => item.value === selected.value) ? [selected, ...models] : models
  const model = selected?.value || choices[0]?.value
  useEffect(() => {
    let active = true
    const providers: Provider[] = JSON.parse(readyKey)
    setLoading(true)
    setError('')
    setModels([])
    void Promise.all(
      providers.map(async (provider) => {
        try {
          const found = await action<string[]>('models', { id: provider.id, refresh: reload > 0 })
          return found.map((m) => modelOption(provider, m))
        } catch (e) {
          if (active) setError(String(e))
          return []
        }
      }),
    ).then((lists) => {
      if (active) {
        setModels(lists.flat())
        setLoading(false)
      }
    })
    return () => {
      active = false
    }
  }, [readyKey, reload])
  const last = messages[messages.length - 1]
  useLayoutEffect(() => {
    const view = scroll.current
    if (view && sticky.current) view.scrollTop = view.scrollHeight
  }, [
    messages.length,
    last?.text,
    last?.reasoning,
    last?.tools.length,
    last?.tools[last.tools.length - 1]?.state,
    history,
  ])
  const chat = useCallback<ChatAction>(
    (command, data) => action('chat', { sessionId, action: command, ...data }),
    [sessionId],
  )
  async function submit() {
    const message = text.trim()
    if (!message || busy || !model || !same) return
    const chosen: Model = JSON.parse(model)
    setText('')
    setSending(true)
    sticky.current = true
    try {
      await chat('send', { text: message, ...chosen })
    } catch (e) {
      setText((previous) => previous || message)
      setError(String(e))
    } finally {
      setSending(false)
    }
  }
  return (
    <section className="as-side">
      <div className="row as-bar">
        {history && (
          <Icon label={t('返回', 'Back')} click={() => setHistory(false)}>
            <ChevronLeft size={16} />
          </Icon>
        )}
        <h3>{history ? t('对话历史', 'History') : t('AI 助手', 'AI assistant')}</h3>
        <div className="spacer" />
        {!history && (
          <Icon label={t('历史记录', 'History')} click={() => setHistory(true)}>
            <History size={16} />
          </Icon>
        )}
        <Icon
          label={t('新对话', 'New chat')}
          disabled={busy}
          click={() => {
            setHistory(false)
            void chat('new')
          }}
        >
          <Plus size={17} />
        </Icon>
        <Icon label={t('AI 设置', 'AI settings')} click={() => setSettings(true)}>
          <Settings2 size={16} />
        </Icon>
        <Icon label={t('关闭助手', 'Close assistant')} click={() => call('sessions.panel', { panel: 'ai' })}>
          <X size={16} />
        </Icon>
      </div>
      {history ? (
        <div className="as-scroll">
          {!state.history.length && <Empty title={t('还没有对话', 'No conversations yet')} />}
          {[true, false].map((mine) => {
            const group = state.history.filter((c) => (c.hostId === state.hostId) === mine)
            return (
              group.length > 0 && (
                <section key={String(mine)}>
                  <h3 className="as-history-heading">
                    {mine ? t('当前主机', 'This host') : t('其他主机', 'Other hosts')}
                  </h3>
                  {group.map((c) => (
                    <div className="row as-history" key={c.id} data-selected={state.conversation === c.id}>
                      <button
                        disabled={busy}
                        onClick={async () => {
                          if (await chat('open', { id: c.id })) {
                            sticky.current = true
                            setHistory(false)
                          } else setError(t('对话加载失败', 'Could not load conversation'))
                        }}
                      >
                        <div className="as-truncate">{c.title}</div>
                        <div className="muted as-truncate">
                          {[mine ? '' : c.hostName, c.model, new Date(c.updatedAt).toLocaleDateString()]
                            .filter(Boolean)
                            .join(' · ')}
                        </div>
                      </button>
                      <Icon label={t('删除', 'Delete')} click={() => setDelete(c.id)}>
                        <Trash2 size={15} />
                      </Icon>
                    </div>
                  ))}
                </section>
              )
            )
          })}
          {deleteId && (
            <Confirm
              title={t('删除对话？', 'Delete conversation?')}
              label={t('删除', 'Delete')}
              cancel={() => setDelete('')}
              accept={async () => {
                await action('deleteChat', { id: deleteId })
                setDelete('')
              }}
            >
              {state.history.find((c) => c.id === deleteId)?.title}
            </Confirm>
          )}
        </div>
      ) : (
        <>
          {state.mode === 'allowAll' && (
            <div className="row as-alert">
              <CircleAlert size={15} />
              {t('工具执行无需审批', 'Tools run without asking')}
            </div>
          )}
          <div
            className="as-scroll as-messages"
            ref={scroll}
            onScroll={(e) => {
              const view = e.currentTarget
              sticky.current = view.scrollHeight - view.scrollTop - view.clientHeight < 55
            }}
          >
            {!messages.length && (
              <div className="as-welcome">
                <WandSparkles size={24} />
                <h3>
                  {readyKey === '[]'
                    ? t('配置 AI 服务商', 'Connect an AI provider')
                    : t('询问助手', 'Ask the assistant')}
                </h3>
                <span className="muted">
                  {readyKey === '[]'
                    ? t('添加 API Key 后即可开始对话。', 'Add an API key to start chatting.')
                    : state.host}
                </span>
                {readyKey === '[]' && (
                  <Button variant="secondary" onClick={() => setSettings(true)}>
                    {t('打开设置', 'Open settings')}
                  </Button>
                )}
              </div>
            )}
            {messages.map((message, i) => (
              <ChatReply
                key={String(state.conversation) + ':' + i}
                message={message}
                send={chat}
                connected={state.connected}
                locale={locale}
              />
            ))}
          </div>
          {readyKey !== '[]' && (
            <div className="as-composer">
              <div className="row">
                <div className="as-grow">
                  {model ? (
                    <Select
                      aria-label={t('模型', 'Model')}
                      value={model}
                      options={choices}
                      onChange={(v) => {
                        const picked: Model = JSON.parse(v)
                        void action('select', { id: picked.providerId, model: picked.model })
                      }}
                    />
                  ) : (
                    <span className="muted">
                      {loading
                        ? t('获取模型中…', 'Loading models…')
                        : t('暂无可用模型', 'No models available')}
                    </span>
                  )}
                </div>
                <Icon
                  label={t('刷新模型', 'Refresh models')}
                  click={() => setReload((n) => n + 1)}
                  disabled={loading}
                >
                  <RefreshCw size={15} />
                </Icon>
              </div>
              <textarea
                rows={3}
                value={text}
                placeholder={t(
                  '输入问题，Shift + Enter 换行',
                  'Ask a question, Shift + Enter for a new line',
                )}
                aria-label={t('消息', 'Message')}
                onChange={(e) => setText(e.target.value)}
                onKeyDown={(e) => {
                  if (
                    e.key === 'Enter' &&
                    !e.shiftKey &&
                    !e.nativeEvent.isComposing &&
                    e.nativeEvent.keyCode !== 229
                  ) {
                    e.preventDefault()
                    void submit()
                  }
                }}
              />
              <div className="row">
                <Button
                  variant={state.attach ? 'secondary' : 'ghost'}
                  aria-pressed={state.attach}
                  onClick={() => chat('attach', { on: !state.attach })}
                  title={t('发送最近 80 行终端输出', 'Include the last 80 terminal lines')}
                >
                  <SquareTerminal size={15} />
                  {state.attach ? t('已附终端', 'Attached') : t('附上终端', 'Attach terminal')}
                </Button>
                <span className="spacer" />
                <Button
                  variant="primary"
                  iconOnly
                  className="icon"
                  aria-label={busy ? t('停止', 'Stop') : t('发送', 'Send')}
                  disabled={!busy && (!text.trim() || !model || !same)}
                  onClick={() => (busy ? chat('stop') : submit())}
                >
                  {busy ? <Square size={14} /> : <ArrowUp size={17} />}
                </Button>
              </div>
            </div>
          )}
        </>
      )}
      {error && (
        <div className="as-error as-alert" role="alert">
          {error}
        </div>
      )}
      {settings && (
        <Dialog title={t('AI 助手设置', 'AI assistant settings')} onClose={() => setSettings(false)} wide>
          <AiSettings />
        </Dialog>
      )}
    </section>
  )
}

function languageOptions() {
  return [
    { value: 'shell', label: 'Shell' },
    { value: 'bash', label: 'Bash' },
    { value: 'python', label: 'Python' },
    { value: 'powershell', label: 'PowerShell' },
    { value: 'node', label: 'Node.js' },
    { value: 'other', label: t('纯文本', 'Plain text') },
  ]
}

function snippetGroups(snippets: Snippet[]) {
  return [...new Set(snippets.map((s) => s.group).filter(Boolean))].sort((a, b) => a.localeCompare(b))
}

function DeleteSnippet({ snippet, close }: { snippet: Snippet; close: () => void }) {
  const state = useAssistant()
  const dirty = state.editors.some((e) => e.snippetId === snippet.id && e.dirty)
  return (
    <Confirm
      title={t('删除片段？', 'Delete snippet?')}
      label={t('删除', 'Delete')}
      cancel={close}
      accept={async () => {
        await action('deleteSnippet', { id: snippet.id })
        close()
      }}
    >
      <div className="as-break">{snippet.name}</div>
      {dirty && (
        <div className="as-error">
          {t('此片段有未保存的更改，删除后草稿也会丢失。', 'This will also discard unsaved edits.')}
        </div>
      )}
    </Confirm>
  )
}

type RunTarget = { snippet: Snippet; execute: boolean; sessionId: string; host: string }
async function run(target: RunTarget, values: Record<string, string> = {}) {
  return action('runSnippet', {
    id: target.snippet.id,
    sessionId: target.sessionId,
    execute: target.execute,
    values,
  })
}

function Variables({ target, close }: { target: RunTarget; close: () => void }) {
  const [values, setValues] = useState<Record<string, string>>({})
  const [running, setRunning] = useState(false)
  const vars = target.snippet.vars
  async function confirm() {
    if (running) return
    setRunning(true)
    try {
      await run(
        target,
        Object.fromEntries(
          vars.map((k) => [k, Object.prototype.hasOwnProperty.call(values, k) ? values[k] : '']),
        ),
      )
      close()
    } finally {
      setRunning(false)
    }
  }
  return (
    <Dialog
      title={target.snippet.name}
      onClose={close}
      footer={
        <>
          <Button onClick={close}>{t('取消', 'Cancel')}</Button>
          <Button variant="primary" disabled={running} onClick={confirm}>
            {target.execute ? t('运行', 'Run') : t('填入终端', 'Insert')}
          </Button>
        </>
      }
    >
      <div className="as-stack">
        <div className="row muted">
          <SquareTerminal size={16} />
          {target.host}
        </div>
        {vars.map((k, i) => (
          <Field key={k} label={k}>
            <Input
              autoFocus={!i}
              autoComplete="off"
              value={Object.prototype.hasOwnProperty.call(values, k) ? values[k] : ''}
              onChange={(e) => setValues({ ...values, [k]: e.target.value })}
            />
          </Field>
        ))}
      </div>
    </Dialog>
  )
}

export function Snippets({ sessionId }: { sessionId?: string }) {
  const state = useAssistant()
  const [search, setSearch] = useState('')
  const [group, setGroup] = useState('')
  const [lang, setLang] = useState('')
  const [target, setTarget] = useState<RunTarget>()
  const [remove, setRemove] = useState<Snippet>()
  const languages = languageOptions()
  const groups = snippetGroups(state.snippets)
  const current = sessionId ?? state.sessionId
  const connected = !!current && state.connected && current === state.sessionId
  const list = state.snippets.filter(
    (s) =>
      (!group || s.group === group) &&
      (!lang || s.language === lang) &&
      [s.name, s.content, s.description, s.group]
        .join(' ')
        .toLocaleLowerCase()
        .includes(search.trim().toLocaleLowerCase()),
  )
  function choose(snippet: Snippet, execute: boolean) {
    if (!connected || !current) return
    const selection = { snippet, execute, sessionId: current, host: state.host ?? '' }
    if (snippet.vars.length) setTarget(selection)
    else void run(selection)
  }
  const add = () => action('editorOpen')
  const title = t('代码片段', 'Snippets')
  const addLabel = t('新建片段', 'New snippet')
  const unavailable = state.snippetsLoading || state.snippetsError
  return (
    <section className={sessionId ? 'as-side as-snips' : 'page as-snips'}>
      {sessionId ? (
        <div className="row as-bar">
          <h3>{title}</h3>
          <div className="spacer" />
          <Icon label={addLabel} click={add} disabled={unavailable}>
            <Plus size={17} />
          </Icon>
          <Icon
            label={t('关闭片段面板', 'Close snippets')}
            click={() => call('sessions.panel', { panel: 'snippets' })}
          >
            <X size={16} />
          </Icon>
        </div>
      ) : (
        <div className="page-head">
          <h1>{title}</h1>
          <span className="spacer" />
          <Button variant="primary" onClick={add} disabled={unavailable}>
            <Plus size={16} />
            {addLabel}
          </Button>
        </div>
      )}
      <div className="as-filter">
        <div className="as-grow">
          <Input
            type="search"
            value={search}
            placeholder={t('搜索名称或代码', 'Search snippets or code')}
            onChange={(e) => setSearch(e.target.value)}
          />
        </div>
        <Select
          value={lang}
          onChange={setLang}
          aria-label={t('语言', 'Language')}
          options={[{ value: '', label: t('全部语言', 'All languages') }, ...languages]}
        />
        {!!groups.length && (
          <Select
            value={group}
            onChange={setGroup}
            aria-label={t('分组', 'Group')}
            options={[
              { value: '', label: t('全部分组', 'All groups') },
              ...groups.map((g) => ({ value: g, label: g })),
            ]}
          />
        )}
      </div>
      {!sessionId && connected && (
        <div className="row muted as-target">
          <SquareTerminal size={15} />
          {t('目标终端', 'Target terminal')} · {state.host}
        </div>
      )}
      <div className={sessionId ? 'as-scroll' : ''}>
        {state.snippetsError ? (
          <div className="as-stack">
            <div role="alert" className="as-error">
              {t(
                '无法读取 snippets.json。请检查文件后重试。',
                'Could not load snippets.json. Check the file and try again.',
              )}
            </div>
            <Button onClick={() => action('retrySnippets')} disabled={state.snippetsLoading}>
              {t('重试', 'Retry')}
            </Button>
          </div>
        ) : state.snippetsLoading ? (
          <span className="muted">{t('读取中…', 'Loading…')}</span>
        ) : !list.length ? (
          <Empty
            title={
              state.snippets.length
                ? t('没有匹配的片段', 'No matching snippets')
                : t('还没有片段', 'No snippets yet')
            }
          >
            {state.snippets.length ? (
              <Button
                onClick={() => {
                  setGroup('')
                  setLang('')
                  setSearch('')
                }}
              >
                {t('清除筛选', 'Clear filters')}
              </Button>
            ) : (
              <Button onClick={add}>{addLabel}</Button>
            )}
          </Empty>
        ) : (
          <div className="as-list">
            {list.map((s) => (
              <article key={s.id} className="card as-snippet">
                <div className="row">
                  <FileCode2 size={17} />
                  <h3 className="as-truncate" title={s.name}>
                    {s.name}
                  </h3>
                  <span className="spacer" />
                  <Icon label={t('编辑', 'Edit')} click={() => action('editorOpen', { id: s.id })}>
                    <Pencil size={15} />
                  </Icon>
                  <Icon label={t('删除', 'Delete')} click={() => setRemove(s)}>
                    <Trash2 size={15} />
                  </Icon>
                </div>
                <div className="muted as-truncate">
                  {languages.find((v) => v.value === s.language)?.label}
                  {s.group ? ' · ' + s.group : ''}
                </div>
                {s.description && <div className="as-desc">{s.description}</div>}
                <pre className="as-preview">{s.content}</pre>
                <div className="row as-snip-actions">
                  <CopyButton text={s.content} />
                  <span className="spacer" />
                  <Icon
                    label={t('填入终端', 'Insert into terminal')}
                    disabled={!connected}
                    click={() => choose(s, false)}
                  >
                    <ClipboardPaste size={16} />
                  </Icon>
                  <Button
                    aria-label={t('运行', 'Run')}
                    disabled={!connected}
                    title={connected ? state.host : t('请先连接终端', 'Connect a terminal first')}
                    onClick={() => choose(s, true)}
                  >
                    <Play size={14} />
                    {t('运行', 'Run')}
                  </Button>
                </div>
              </article>
            ))}
          </div>
        )}
      </div>
      {target && <Variables target={target} close={() => setTarget(undefined)} />}
      {remove && <DeleteSnippet snippet={remove} close={() => setRemove(undefined)} />}
    </section>
  )
}

function codeLanguage(language: string) {
  switch (language) {
    case 'python':
      return python()
    case 'node':
      return javascript()
    case 'powershell':
      return StreamLanguage.define(powerShell)
    case 'shell':
    case 'bash':
      return StreamLanguage.define(shell)
    default:
      return []
  }
}

type Cursor = { line: number; column: number }
function CodeEditor({
  language,
  content,
  update,
  move,
}: {
  language: string
  content: string
  update: (text: string) => void
  move: (cursor: Cursor) => void
}) {
  const element = useRef<HTMLDivElement>(null)
  const editor = useRef<EditorView | null>(null)
  const mode = useRef(new Compartment())
  const change = useRef(update)
  change.current = update
  useLayoutEffect(() => {
    if (!element.current) return
    const view = new EditorView({
      parent: element.current,
      state: EditorState.create({
        doc: content,
        extensions: [
          keymap.of([indentWithTab]),
          basicSetup,
          syntaxHighlighting(classHighlighter),
          mode.current.of(codeLanguage(language)),
          EditorView.contentAttributes.of({ 'aria-label': t('片段代码', 'Snippet code') }),
          EditorView.updateListener.of((transaction) => {
            if (transaction.docChanged) change.current(transaction.state.doc.toString())
            if (transaction.selectionSet || transaction.docChanged) {
              const offset = transaction.state.selection.main.head
              const line = transaction.state.doc.lineAt(offset)
              move({ line: line.number, column: offset - line.from + 1 })
            }
          }),
        ],
      }),
    })
    editor.current = view
    return () => {
      view.destroy()
      editor.current = null
    }
  }, [])
  useEffect(() => {
    editor.current?.dispatch({ effects: mode.current.reconfigure(codeLanguage(language)) })
  }, [language])
  useLayoutEffect(() => {
    const view = editor.current
    if (view && view.state.doc.toString() !== content) {
      view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: content } })
    }
  }, [content])
  return <div className="as-cm" ref={element} />
}

// Survive workbench/terminal switches without persisting unsaved code to disk.
const drafts = new Map<string, Draft>()

export function SnippetEditor({ id }: { id: string }) {
  const state = useAssistant()
  const tab = state.editors.find((e) => e.id === id)
  useEffect(() => {
    for (const key of drafts.keys()) {
      if (!state.editors.some((editor) => editor.id === key)) drafts.delete(key)
    }
  }, [state.editors])
  if (!tab) return null
  return (
    <Editor
      key={id}
      id={id}
      existing={state.snippets.find((s) => s.id === tab.snippetId)}
      snippets={state.snippets}
    />
  )
}

function Editor({ id, existing, snippets }: { id: string; existing?: Snippet; snippets: Snippet[] }) {
  const initial = useRef<Draft>({
    name: existing?.name ?? '',
    group: existing?.group ?? '',
    description: existing?.description ?? '',
    content: existing?.content ?? '',
    language: existing?.language ?? 'shell',
  })
  const [draft, setDraft] = useState<Draft>(() => drafts.get(id) ?? initial.current)
  const [cursor, move] = useState<Cursor>({ line: 1, column: 1 })
  const [saving, setSaving] = useState(false)
  const [remove, setRemove] = useState(false)
  const [error, setError] = useState('')
  const groups = snippetGroups(snippets)
  const valid = !!draft.name.trim() && !!draft.content.trim()
  const dirty = (Object.keys(draft) as (keyof Draft)[]).some((key) => draft[key] !== initial.current[key])
  const vars = [
    ...new Set(
      Array.from(draft.content.matchAll(/\{\{\s*([a-zA-Z0-9_.\-\u4e00-\u9fff]+)\s*\}\}/g), (m) => m[1]),
    ),
  ]
  function patch(changes: Partial<Draft>) {
    const next = { ...draft, ...changes }
    drafts.set(id, next)
    setDraft(next)
  }
  useLayoutEffect(() => {
    void action('editorMeta', { id, dirty, name: draft.name, language: draft.language })
  }, [id, dirty, draft.name, draft.language])
  const save = useCallback(async () => {
    if (!valid || saving) return
    setSaving(true)
    setError('')
    try {
      await action('saveSnippet', { id, ...draft })
      drafts.delete(id)
    } catch (e) {
      setError(String(e))
      setSaving(false)
    }
  }, [draft, id, valid, saving])
  useEffect(() => {
    function handle(event: KeyboardEvent) {
      if (
        (event.metaKey || event.ctrlKey) &&
        event.key.toLowerCase() === 's' &&
        !document.querySelector('[role=dialog]')
      ) {
        event.preventDefault()
        void save()
      }
    }
    window.addEventListener('keydown', handle, true)
    return () => window.removeEventListener('keydown', handle, true)
  }, [save])
  async function importFile() {
    const file = await action<Pick<Draft, 'language' | 'name' | 'content'> | null>('import')
    if (file)
      patch({
        name: draft.name || file.name,
        language: file.language === 'other' ? draft.language : file.language,
        content: file.content,
      })
  }
  return (
    <section className="as-editor">
      <div className="as-source">
        <div className="row as-editor-tools">
          <FileCode2 size={17} />
          <h3 className="as-truncate">{draft.name || t('未命名片段', 'Untitled snippet')}</h3>
          <span className="spacer" />
          <Button variant="ghost" onClick={importFile}>
            <FileUp size={16} />
            {t('从文件导入', 'Import file')}
          </Button>
        </div>
        <CodeEditor
          content={draft.content}
          language={draft.language}
          update={(content) => patch({ content })}
          move={move}
        />
        <div className="row muted as-editor-foot">
          <span>
            {t('行 ', 'Ln ')}
            {cursor.line} · {t('列 ', 'Col ')}
            {cursor.column}
          </span>
          <span>
            {draft.content.split('\n').length}
            {t(' 行', ' lines')}
          </span>
          <span>
            {draft.content.length}
            {t(' 个字符', ' characters')}
          </span>
          <span className="spacer" />
          {dirty && t('未保存', 'Unsaved')}
        </div>
      </div>
      <div className="as-meta">
        <div className="as-scroll as-stack">
          <h3>{t('片段信息', 'Snippet details')}</h3>
          <Field label={t('名称', 'Name')}>
            <Input value={draft.name} onChange={(e) => patch({ name: e.target.value })} />
          </Field>
          <Field label={t('语言', 'Language')}>
            <Select
              options={languageOptions()}
              value={draft.language}
              onChange={(language) => patch({ language })}
            />
          </Field>
          <Field label={t('分组', 'Group')}>
            <Input
              list="as-groups"
              placeholder={t('可选', 'Optional')}
              value={draft.group}
              onChange={(e) => patch({ group: e.target.value })}
            />
          </Field>
          <datalist id="as-groups">
            {groups.map((g) => (
              <option value={g} key={g} />
            ))}
          </datalist>
          <Field label={t('说明', 'Description')}>
            <Input value={draft.description} onChange={(e) => patch({ description: e.target.value })} />
          </Field>
          <div className="as-stack">
            <div>{t('运行参数', 'Parameters')}</div>
            <div className="muted">
              {t(
                '使用 {{变量名}} 在运行时填入参数。脚本正文存储在本机，不要写入密钥。',
                'Use {{name}} for values supplied at run time. Scripts are stored locally. Keep secrets out of the code.',
              )}
            </div>
            {!!vars.length && (
              <div className="row as-vars">
                {vars.map((v) => (
                  <code key={v}>{v}</code>
                ))}
              </div>
            )}
            <div className="muted">
              {draft.language === 'other' ||
              (draft.language === 'shell' && !draft.content.trimEnd().includes('\n'))
                ? t('直接发送到当前终端。', 'Sent directly to the current terminal.')
                : t(
                    '通过对应解释器运行，不会创建临时脚本文件。',
                    'Runs with the selected interpreter without creating a temporary script.',
                  )}
            </div>
          </div>
          {error && (
            <div className="as-error" role="alert">
              {error}
            </div>
          )}
        </div>
        <div className="row as-actions">
          {existing && (
            <Icon label={t('删除', 'Delete')} click={() => setRemove(true)}>
              <Trash2 size={16} />
            </Icon>
          )}
          <span className="spacer" />
          <Button onClick={() => action('editorClose', { id })}>{t('取消', 'Cancel')}</Button>
          <Button variant="primary" disabled={!valid || saving} onClick={save}>
            {t('保存', 'Save')}
          </Button>
        </div>
      </div>
      {remove && existing && <DeleteSnippet snippet={existing} close={() => setRemove(false)} />}
    </section>
  )
}
