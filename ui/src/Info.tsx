import { useEffect, useRef, useState } from 'react'
import { HardDrive, RefreshCw, X } from 'lucide-react'
import { call, t, useApp } from './bridge'
import { Button, Progress, Tabs, TabsList, TabsTrigger } from './ui'
import { TabsContent } from './components/arc/tabs/tabs'
import linux from '../../assets/icons/platforms/linux.svg?inline'
import windows from '../../assets/icons/platforms/windows.svg?inline'
import macos from '../../assets/icons/platforms/macos.svg?inline'
import './info.css'

type Disk = { device: string; mount: string; used: number; total: number; free: number }
type Process = { pid: number; name: string; user: string | null; cpu: number; memory: number }
type Stats = {
  name: string | null
  os: string | null
  kernel: string | null
  uptime: string | null
  platform: 'linux' | 'windows' | 'macos' | null
  load: number[] | null
  cores: number | null
  cpu: number | null
  memory: number | null
  used: number | null
  disks: Disk[]
  processes: Process[]
}

const platforms = { linux, windows, macos }
function bytes(value: number) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB']
  let index = 0
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024
    index++
  }
  return value.toFixed(index && value < 100 ? 1 : 0) + ' ' + units[index]
}

function Basic({ stats: s }: { stats: Stats }) {
  return (
    <dl className="info-details">
      <dt>{t('主机名', 'Host')}</dt>
      <dd>{s.name || '–'}</dd>
      <dt>{t('操作系统', 'OS')}</dt>
      <dd>
        {s.platform && (
          <span
            aria-label={s.platform}
            role="img"
            className="info-platform"
            style={{
              maskImage: 'url("' + platforms[s.platform] + '")',
              WebkitMaskImage: 'url("' + platforms[s.platform] + '")',
            }}
          />
        )}
        {s.os || s.platform || '–'}
      </dd>
      <dt>{t('内核', 'Kernel')}</dt>
      <dd>{s.kernel || '–'}</dd>
      <dt>{t('运行时间', 'Uptime')}</dt>
      <dd>{s.uptime || '–'}</dd>
      <dt>{t('CPU 核心', 'CPU cores')}</dt>
      <dd>{s.cores ?? '–'}</dd>
    </dl>
  )
}

function Meter({ label, value, pending }: { label: string; value: number | null; pending?: boolean }) {
  if (value == null)
    return (
      <div className="row">
        <span>{label}</span>
        <div className="spacer" />
        <span className="muted">{pending ? t('采样中…', 'Sampling…') : t('不可用', 'Unavailable')}</span>
      </div>
    )
  const percent = Math.min(100, Math.max(0, value))
  return (
    <div className="info-meter" data-critical={percent >= 90}>
      <Progress value={percent} label={label} />
      <span>{percent.toFixed(1)}%</span>
    </div>
  )
}

function Performance({ stats: s }: { stats: Stats }) {
  const memory = s.used != null && s.memory && s.memory > 0 ? (s.used / s.memory) * 100 : null
  return (
    <div className="info-resources">
      <Meter label="CPU" value={s.cpu} pending={s.cpu == null && s.platform === 'linux'} />
      <div>
        <Meter label={t('内存', 'Memory')} value={memory} />
        {s.used != null && s.memory != null && (
          <div className="muted info-size">
            {bytes(s.used)} / {bytes(s.memory)}
          </div>
        )}
      </div>
      {s.load?.length === 3 && (
        <div>
          <div className="muted">{t('平均负载', 'Load average')}</div>
          <div className="info-load">
            {s.load.map((v, i) => (
              <div key={i}>
                <span>{v.toFixed(2)}</span>
                <small className="muted">
                  {[1, 5, 15][i]}
                  {t(' 分钟', ' min')}
                </small>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  )
}

function Disks({ disks }: { disks: Disk[] }) {
  if (!disks.length) return <p className="muted">{t('没有磁盘数据', 'No disk data available')}</p>
  return disks.map((d) => (
    <section className="info-disk" key={d.device + '_' + d.mount}>
      <div className="row">
        <HardDrive size={15} />
        <strong>{d.mount}</strong>
      </div>
      {d.device !== d.mount && <span className="muted">{d.device}</span>}
      <Meter label={t('已用', 'Used')} value={d.total > 0 ? (d.used / d.total) * 100 : null} />
      <div className="muted info-size">
        {bytes(d.used)} / {bytes(d.total)} · {t('可用 ', 'Free ')}
        {bytes(d.free)}
      </div>
    </section>
  ))
}

function Processes({ processes }: { processes: Process[] }) {
  if (!processes.length) return <p className="muted">{t('没有进程数据', 'No process data available')}</p>
  return (
    <table className="info-process">
      <thead>
        <tr>
          <th>
            {t('进程', 'Process')} · {processes.length}
          </th>
          <th>CPU</th>
          <th>{t('内存', 'Memory')}</th>
        </tr>
      </thead>
      <tbody>
        {processes.map((p) => (
          <tr key={p.pid}>
            <td>
              <div title={p.name}>{p.name}</div>
              <small className="muted">
                PID {p.pid}
                {p.user && ' · ' + p.user}
              </small>
            </td>
            <td>{p.cpu.toFixed(1)}%</td>
            <td>{bytes(p.memory)}</td>
          </tr>
        ))}
      </tbody>
    </table>
  )
}

export function Info({ id }: { id: string }) {
  const session = useApp().sessions.items[id]
  const connected = session?.status === 'connected'
  // A reconnect can replace the underlying shell while the panel stays open.
  return <Samples key={id + ':' + session?.connectedAt + ':' + connected} id={id} connected={connected} />
}

function Samples({ id, connected }: { id: string; connected: boolean }) {
  const [stats, setStats] = useState<Stats>()
  const [failed, setFailed] = useState(false)
  const [pending, setPending] = useState(false)
  const refresh = useRef<() => void>(() => {})
  useEffect(() => {
    if (!connected) return
    let mounted = true
    let active = false
    async function sample() {
      if (!mounted || active) return
      active = true
      setPending(true)
      try {
        const next = await call<Stats | null>('sessions.stats', { id })
        if (!mounted) return
        setFailed(!next)
        if (next) setStats(next)
      } catch {
        if (mounted) setFailed(true)
      } finally {
        active = false
        if (mounted) setPending(false)
      }
    }
    refresh.current = sample
    void sample()
    const timer = window.setInterval(sample, 5000)
    return () => {
      mounted = false
      window.clearInterval(timer)
    }
  }, [id, connected])
  const title = t('系统信息', 'System info')
  const labels = [
    ['basic', t('基本', 'System')],
    ['performance', t('性能', 'Usage')],
    ['disks', t('磁盘', 'Disks')],
    ['processes', t('进程', 'Processes')],
  ]
  const message = !connected
    ? t('连接后显示系统信息。', 'Connect to see system information.')
    : failed
      ? stats
        ? t('刷新失败，显示上次采样。', 'Refresh failed. Showing the previous sample.')
        : t('暂时无法获取系统信息。', 'System information is unavailable.')
      : !stats
        ? t('正在读取系统信息…', 'Loading system information…')
        : null
  return (
    <section className="info-panel" aria-label={title}>
      <div className="row info-header">
        <h3>{title}</h3>
        <span className="spacer" />
        <Button
          variant="ghost"
          iconOnly
          title={t('刷新系统信息', 'Refresh system info')}
          disabled={!connected || pending}
          onClick={() => refresh.current()}
        >
          <RefreshCw size={15} />
        </Button>
        <Button
          variant="ghost"
          iconOnly
          title={t('关闭信息面板', 'Close info panel')}
          onClick={() => call('sessions.panel', { panel: 'info' })}
        >
          <X size={16} />
        </Button>
      </div>
      <Tabs className="info-tabs" defaultValue="basic">
        <TabsList aria-label={title}>
          {labels.map(([key, label]) => (
            <TabsTrigger key={key} value={key}>
              {label}
            </TabsTrigger>
          ))}
        </TabsList>
        {labels.map(([key]) => (
          <TabsContent key={key} value={key} className="info-body">
            {message && (
              <p className="muted" role="status">
                {message}
              </p>
            )}
            {stats &&
              (key === 'basic' ? (
                <Basic stats={stats} />
              ) : key === 'performance' ? (
                <Performance stats={stats} />
              ) : key === 'disks' ? (
                <Disks disks={stats.disks} />
              ) : (
                <Processes processes={stats.processes} />
              ))}
          </TabsContent>
        ))}
      </Tabs>
    </section>
  )
}
