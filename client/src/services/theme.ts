import { flushSync } from 'react-dom'

/** Runs a theme change as one soft cross-fade of the whole page, where the browser can. */
export function fadeTheme(change: () => void) {
  const still = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (still || !document.startViewTransition) return change()
  const root = document.documentElement
  root.classList.add('theme-fade')
  const fade = document.startViewTransition(() => flushSync(change))
  fade.ready.catch(() => {}) // skipped, e.g. in a hidden tab: the change itself still happens
  void fade.finished.finally(() => root.classList.remove('theme-fade'))
}
