import fontUrl from '@fontsource/patrick-hand/files/patrick-hand-latin-400-normal.woff2?url'
import type { Rect } from '../../services/board/types'

async function dataUrl(url: string): Promise<string> {
  const blob = await (await fetch(url, { credentials: 'include' })).blob()
  return new Promise((resolve, reject) => { const reader = new FileReader(); reader.onload = () => resolve(String(reader.result)); reader.onerror = () => reject(reader.error); reader.readAsDataURL(blob) })
}

/** The drawing as a PNG file. A picture from SVG cannot load anything, so font and images go inside. */
export async function exportPng(scene: SVGGElement, area: Rect, name: string) {
  const pad = 32, copy = scene.cloneNode(true) as SVGGElement, colors = getComputedStyle(scene)
  copy.removeAttribute('transform')
  await Promise.all([...copy.querySelectorAll('image')].map(async image => image.setAttribute('href', await dataUrl(image.getAttribute('href')!).catch(() => ''))))
  const w = area.w + pad * 2, h = area.h + pad * 2, scale = Math.min(2, 8000 / Math.max(w, h))
  const drawing = new XMLSerializer().serializeToString(copy).replace(/var\((--[\w-]+)\)/g, (_, variable) => colors.getPropertyValue(variable).trim())
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${w * scale}" height="${h * scale}" viewBox="${area.x - pad} ${area.y - pad} ${w} ${h}"><style>@font-face{font-family:"Patrick Hand";src:url(${await dataUrl(fontUrl)})}</style><rect x="${area.x - pad}" y="${area.y - pad}" width="${w}" height="${h}" fill="${colors.getPropertyValue('--board-bg').trim()}"/>${drawing}</svg>`
  const picture = new Image()
  picture.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`
  await picture.decode()
  const canvas = document.createElement('canvas')
  canvas.width = Math.ceil(w * scale); canvas.height = Math.ceil(h * scale)
  canvas.getContext('2d')!.drawImage(picture, 0, 0)
  const link = document.createElement('a')
  link.download = `${name.replace(/[^\p{L}\p{N} _-]+/gu, '').trim() || 'board'}.png`
  link.href = canvas.toDataURL('image/png')
  link.click()
}
