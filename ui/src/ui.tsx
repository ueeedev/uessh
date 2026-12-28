import { createContext, useContext, forwardRef, type ReactNode, type InputHTMLAttributes } from 'react'
import { Button as ArcButton, type ButtonProps } from './components/arc/button/button'
import { Input as ArcInput } from './components/arc/input/input'
import { Dialog as Modal, DialogContent } from './components/arc/dialog/dialog'
import { Select as ArcSelect } from './components/arc/select/select'
import { Switch as ArcSwitch } from './components/arc/switch/switch'
import { EmptyState } from './components/arc/empty-state/empty-state'
import { Tooltip } from './components/arc/tooltip/tooltip'
export { Progress } from './components/arc/progress/progress'
export { Tabs, TabsList, TabsTrigger } from './components/arc/tabs/tabs'
export { useToastStack } from './components/arc/toast-stack/toast-stack'

const Label = createContext('')

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { title, variant = 'secondary', size = 'sm', type = 'button', ...props },
  ref,
) {
  const control = (
    <ArcButton ref={ref} type={type} size={size} variant={variant} aria-label={title} {...props} />
  )
  return title ? <Tooltip content={title}>{control}</Tooltip> : control
})

export const Input = forwardRef<HTMLInputElement, InputHTMLAttributes<HTMLInputElement>>(
  function Input(props, ref) {
    const label = useContext(Label)
    return (
      <ArcInput label="" aria-label={label || props.placeholder} autoComplete="off" {...props} ref={ref} />
    )
  },
)

export function Field({ label, children }: { label: ReactNode; children: ReactNode }) {
  return (
    <div className="arc-field">
      <div className="field-caption">{label}</div>
      <Label.Provider value={typeof label === 'string' ? label : ''}>{children}</Label.Provider>
    </div>
  )
}

export function Select({
  value,
  onChange,
  options,
  disabled,
  ...rest
}: {
  value: string
  onChange: (value: string) => void
  disabled?: boolean
  options: { value: string; label: string; disabled?: boolean }[]
  className?: string
  'aria-label'?: string
}) {
  const label = useContext(Label)
  // Radix reserves the empty string for a placeholder. Encode every value
  // uniformly so "no group"/"system default" can be selected like any option.
  return (
    <div className="arc-select">
      <ArcSelect
        {...rest}
        label={rest['aria-label'] ?? (label || options.find((o) => o.value === value)?.label || '')}
        value={'v' + value}
        onValueChange={(key) => onChange(key.slice(1))}
        options={options.map((o) => ({ ...o, value: 'v' + o.value }))}
        disabled={disabled}
      />
    </div>
  )
}

export function Switch({
  checked,
  onChange,
  ...rest
}: {
  checked: boolean
  onChange: (checked: boolean) => void
  disabled?: boolean
  'aria-label'?: string
}) {
  return (
    <ArcSwitch
      checked={checked}
      onCheckedChange={onChange}
      aria-label={useContext(Label) || undefined}
      {...rest}
    />
  )
}

export function Empty({ title, children }: { title: string; children?: ReactNode }) {
  return <EmptyState title={title} description="" action={children} />
}

export function Dialog({
  title,
  onClose,
  children,
  footer,
  wide,
}: {
  title: string
  onClose: () => void
  children: ReactNode
  footer?: ReactNode
  wide?: boolean
}) {
  return (
    <Modal
      open
      onOpenChange={(open) => {
        if (!open) onClose()
      }}
    >
      <DialogContent
        title={title}
        className={wide ? 'uessh-modal wide' : 'uessh-modal'}
        aria-describedby={undefined}
      >
        {children}
        {footer && <div className="row modal-actions">{footer}</div>}
      </DialogContent>
    </Modal>
  )
}
