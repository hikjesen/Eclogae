import he from 'he'
import { dateFormat } from 'lx/common.ts'

export { formatPlayTime, sizeFormate } from 'lx/common.ts'
export { dateFormat }
export const decodeName = text => text ? he.decode(text) : ''

export function dateFormat2(time) {
  const ts = Number(time)
  if (!Number.isFinite(ts) || ts <= 0) return ''
  const differ = Math.trunc((Date.now() - ts) / 1000)
  if (differ < 60) return '刚刚'
  if (differ < 3600) return `${Math.trunc(differ / 60)}分钟前`
  if (differ < 86400) return `${Math.trunc(differ / 3600)}小时前`
  return dateFormat(ts)
}

export function formatPlayCount(num) {
  if (num > 100000000) return `${Math.trunc(num / 10000000) / 10}亿`
  if (num > 10000) return `${Math.trunc(num / 1000) / 10}万`
  return String(num)
}
