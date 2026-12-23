import { execFile } from 'node:child_process'

export interface SandboxExecutionResult {
  success: boolean
  result?: any
  logs: string[]
  error?: string
  executionTimeMs: number
}

// The code comes from an AI model, which can be talked into things by a note or
// a web page. node:vm alone is not a security wall, so the code runs in its own
// process: no environment (no keys), no files, no child processes, little
// memory, and it is killed when time is up. Inside, it gets a separate global
// with no object from outside, and text cannot be turned into code.
const HELPERS = `
  const logs = [], text = a => typeof a === 'object' ? JSON.stringify(a) : String(a)
  const log = tag => (...args) => { if (logs.length < 500) logs.push(tag + args.map(text).join(' ')) }
  const console = { log: log(''), info: log(''), warn: log('[warn] '), error: log('[error] ') }
  const sum = arr => Array.isArray(arr) ? arr.reduce((acc, v) => acc + (Number(v) || 0), 0) : 0
  const avg = arr => Array.isArray(arr) && arr.length ? sum(arr) / arr.length : 0
  const mean = avg
  const median = arr => {
    if (!Array.isArray(arr) || !arr.length) return 0
    const sorted = arr.map(Number).sort((a, b) => a - b), mid = Math.floor(sorted.length / 2)
    return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
  }
  const stddev = arr => {
    if (!Array.isArray(arr) || arr.length <= 1) return 0
    const nums = arr.map(Number), m = nums.reduce((a, b) => a + b, 0) / nums.length
    return Math.sqrt(nums.reduce((acc, v) => acc + (v - m) ** 2, 0) / (nums.length - 1))
  }
  const range = (start, end, step = 1) => { const res = []; if (step > 0) for (let i = start; i < end; i += step) res.push(i); return res }
  const roundTo = (num, decimals = 2) => { const factor = 10 ** decimals; return Math.round((Number(num) || 0) * factor) / factor }
  const percent = (val, total) => total ? Math.round(((Number(val) || 0) / Number(total)) * 10000) / 100 : 0
  const factorial = n => { const num = Math.floor(Number(n) || 0); if (num > 170) return Infinity; let res = 1; for (let i = 2; i <= num; i++) res *= i; return res }
`
const RUNNER = `
  const vm = require('node:vm')
  let code = ''
  process.stdin.setEncoding('utf8').on('data', part => { code += part }).on('end', () => {
    let out
    try {
      const context = vm.createContext(vm.constants.DONT_CONTEXTIFY, { codeGeneration: { strings: false, wasm: false } })
      const timeout = Number(process.argv[1])
      out = new vm.Script('"use strict"; (() => {' + ${JSON.stringify(HELPERS)} + '; const stringify = JSON.stringify; try { const result = (() => {\\n' + code + '\\n})(); let shown; try { shown = stringify({ success: true, result, logs }) } catch { shown = stringify({ success: true, result: String(result), logs }) } return shown } catch (error) { return stringify({ success: false, error: String(error && error.message || error), logs }) } })()').runInContext(context, { timeout })
      if (typeof out !== 'string') throw new Error('The code gave no usable result.')
    } catch (error) { out = JSON.stringify({ success: false, error: String(error && error.message || error), logs: [] }) }
    process.stdout.write(out, () => process.exit(0))
  })
`

export function executeInSandbox(code: string, timeoutMs = 2500): Promise<SandboxExecutionResult> {
  const started = Date.now()
  return new Promise(resolve => {
    const child = execFile(process.execPath, ['--permission', '--max-old-space-size=64', '-e', RUNNER, String(timeoutMs)],
      { env: {}, timeout: timeoutMs + 2000, killSignal: 'SIGKILL', maxBuffer: 1024 * 1024 }, (failed, stdout) => {
        const executionTimeMs = Date.now() - started
        try { resolve({ ...JSON.parse(stdout), executionTimeMs }) }
        catch { resolve({ success: false, logs: [], error: failed?.message.includes('maxBuffer') ? 'The output is too long.' : 'The code was stopped: it took too long or used too much memory.', executionTimeMs }) }
      })
    child.stdin?.on('error', () => {}) // the process may already be gone
    child.stdin?.end(code)
  })
}
