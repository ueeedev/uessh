import { test, expect, type Page } from '@playwright/test'
import { boot } from './fixture'

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true })
const field = (page: Page, name: string) => page.getByLabel(name, { exact: true })
const hosts = ['入口', '跳板', '目标'].map((name, i) => ({
  id: 'h' + i,
  displayName: name,
  label: name,
  address: '10.0.0.' + (i + 1),
  username: 'ops',
  target: 'ops@10.0.0.' + (i + 1) + (i === 1 ? ':2222' : ''),
  port: i === 1 ? 2222 : 22,
  authMethod: 'password',
  reach: 'up',
  latency: 5,
}))

async function args(page: Page, op: string) {
  return page.evaluate(
    (method) => (window as any).calls.filter((c: any) => c.method === method).at(-1)?.args,
    'workbench.' + op,
  )
}

test('the terminal picker waits for a successful host read before offering creation', async ({ page }) => {
  await boot(page, { workbench: { loading: { hosts: true } } })
  await button(page, '新建终端').click()
  const picker = page.getByRole('dialog')
  await expect(picker.getByText('读取中…')).toBeVisible()
  await expect(button(page, '添加 SSH 主机')).toHaveCount(0)
  await page.evaluate(() => (window as any).emit({ workbench: { loading: {}, errors: { hosts: 'bad' } } }))
  await expect(picker.getByRole('alert')).toHaveText('读取主机列表失败')
  await expect(button(page, '添加 SSH 主机')).toHaveCount(0)
  await expect(picker.getByRole('button', { name: '本地终端' })).toBeVisible()
  await page.evaluate(() => (window as any).emit({ workbench: { errors: {} } }))
  await button(page, '添加 SSH 主机').click()
  await expect(page.getByRole('dialog', { name: '新建主机' })).toBeVisible()
})

test('host editor preserves changes on cancel and only sends the selected login method', async ({ page }) => {
  await boot(page)
  await expect(page.getByText('还没有主机')).toBeVisible()
  await button(page, '新建主机').click()
  await field(page, '名称').fill('演示')
  await field(page, '地址').fill('example.test')
  await field(page, '用户名').fill('ops')
  await field(page, '密码').fill('example-only')
  await page.getByRole('dialog').getByRole('button', { name: '新建分组' }).click()
  await field(page, '新分组名称').fill('测试')
  await page.keyboard.press('Escape')
  await button(page, '继续编辑').click()
  await expect(field(page, '地址')).toHaveValue('example.test')
  await expect(field(page, '新分组名称')).toHaveValue('测试')
  await button(page, '保存').click()
  await expect
    .poll(() => args(page, 'saveHost'))
    .toMatchObject({
      label: '演示',
      address: 'example.test',
      username: 'ops',
      port: '22',
      password: 'example-only',
      newGroupName: '测试',
      authMethod: 'password',
    })
  expect(await args(page, 'saveHost')).not.toHaveProperty('privateKey')
})

test('group and reusable key editors dispatch separate commands', async ({ page }) => {
  await boot(page)
  await button(page, '新建分组').click()
  await field(page, '分组名称').fill('工作')
  await button(page, '保存').click()
  await expect.poll(() => args(page, 'saveGroup')).toEqual({ name: '工作' })
  await page.locator('[data-page="keys"]').click()
  await expect(page.getByText('还没有密钥')).toBeVisible()
  await button(page, '添加密钥').click()
  await field(page, '名称').fill('测试密钥')
  await field(page, '私钥').fill('fixture-text')
  await button(page, '保存').click()
  await expect
    .poll(() => args(page, 'saveKey'))
    .toMatchObject({ name: '测试密钥', privateKey: 'fixture-text' })
})

test('host filter and double-click use the host id without requesting credentials', async ({ page }) => {
  await boot(page, { workbench: { hosts } })
  await field(page, '搜索主机').fill('10.0.0.2')
  await expect(page.getByText('入口', { exact: true })).toHaveCount(0)
  await page.getByText('跳板', { exact: true }).dblclick()
  await expect.poll(() => args(page, 'connect')).toEqual({ id: 'h1' })
  expect(await args(page, 'hostSecrets')).toBeUndefined()
})

test('forwarding supports local and dynamic rules and previews the effective CLI', async ({ page }) => {
  await boot(page, { workbench: { hosts } })
  await page.locator('[data-page="forwarding"]').click()
  await button(page, '新建转发').click()
  await field(page, '监听端口').fill('8123')
  await field(page, '目标端口').fill('8000')
  await expect(page.getByText('ssh -N -L 127.0.0.1:8123:127.0.0.1:8000 ops@10.0.0.1')).toBeVisible()
  await field(page, '监听端口').clear()
  await page.getByRole('tab', { name: '动态 (-D)' }).click()
  await expect(field(page, '目标端口')).toHaveCount(0)
  await expect(field(page, '监听端口')).toHaveValue('1080')
  await page.getByRole('switch', { name: '连接主机时自动启动' }).click()
  await button(page, '保存').click()
  await expect
    .poll(() => args(page, 'saveForward'))
    .toMatchObject({
      type: 'dynamic',
      hostId: 'h0',
      bindPort: '1080',
      autoStart: true,
    })
  expect(await args(page, 'saveForward')).not.toHaveProperty('targetPort')
})

test('multi-hop editor excludes used hosts and preserves the reordered route', async ({ page }) => {
  await boot(page, { workbench: { hosts } })
  await page.locator('[data-page="onion"]').click()
  await button(page, '新建洋葱连接').click()
  await button(page, '新增中间节点').click()
  await page.getByText('入口', { exact: true }).click()
  await button(page, '新增中间节点').click()
  await expect(page.getByText('已在链路中')).toBeVisible()
  await page.getByText('跳板', { exact: true }).click()
  await button(page, '选择结束节点').click()
  await page.getByText('目标', { exact: true }).click()
  await button(page, '上移').last().click()
  await expect(page.getByText('ssh -J ops@10.0.0.2:2222,ops@10.0.0.1 ops@10.0.0.3')).toBeVisible()
  await button(page, '保存').click()
  await expect
    .poll(() => args(page, 'saveRoute'))
    .toMatchObject({
      jumpHostIds: ['h1', 'h0'],
      targetHostId: 'h2',
    })
})
