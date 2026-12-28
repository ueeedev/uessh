import { useSyncExternalStore } from 'react'

export type Message = Record<string, any>
declare global {
  interface Window {
    uesshReceive: (message: Message) => void
    uesshCall: (method: string, args: Message) => Promise<any>
  }
}

let snapshot: Message = { ready: false }
const listeners = new Set<() => void>()
const receivers = new Set<(message: Message) => void>()
const subscribe = (callback: () => void) => {
  listeners.add(callback)
  return () => {
    listeners.delete(callback)
  }
}
export function receive(callback: (message: Message) => void) {
  receivers.add(callback)
  return () => {
    receivers.delete(callback)
  }
}
export function useApp(): Message {
  return useSyncExternalStore(subscribe, () => snapshot)
}
export function t(zh: string, en: string) {
  return snapshot.locale === 'zh' ? zh : en
}

window.uesshReceive = (message) => {
  if (message.type === 'state') {
    snapshot = { ...message.state, ready: true }
    const root = document.documentElement
    root.lang = snapshot.locale
    root.dataset.theme = snapshot.theme
    const accent = snapshot.accent
    for (const key of ['--accent', '--control-on', '--link-accent']) {
      if (accent) root.style.setProperty(key, accent)
      else root.style.removeProperty(key)
    }
    listeners.forEach((fn) => fn())
  }
  receivers.forEach((fn) => fn(message))
}

export async function call<T = any>(method: string, args: Message = {}): Promise<T> {
  return window.uesshCall(method, args)
}

let lastInput = 0
function activity() {
  if (!snapshot.ready || snapshot.locked || !snapshot.settings.hasPassword || Date.now() - lastInput < 1000)
    return
  lastInput = Date.now()
  void call('activity')
}
for (const event of ['keydown', 'pointerdown', 'wheel']) {
  window.addEventListener(event, activity, { capture: true, passive: true })
}
