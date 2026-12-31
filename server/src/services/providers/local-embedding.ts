import { createHash } from 'node:crypto'
import { createReadStream, createWriteStream } from 'node:fs'
import { access, mkdir, rename, rm } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'
import { Readable } from 'node:stream'
import { pipeline as pump } from 'node:stream/promises'
import { fileURLToPath } from 'node:url'
import type { FeatureExtractionPipeline } from '@huggingface/transformers'

// Muse's own embedding model, so search by meaning works without any provider.
// It runs on the CPU inside this process; no text leaves the server. The Docker
// image has the files; in development they are downloaded once (about 130 MB).

const NAME = 'minilm'
const REPO = 'Xenova/paraphrase-multilingual-MiniLM-L12-v2' // Apache-2.0, about 50 languages
const REVISION = '2c4055b12046f11709e9df2c122e59ffbdc2f900'
const FILES = {
  'config.json': '05b570bff786faa5c4604152aa16f19f77ed6dfc31e47dd0f3dd987078693ac7',
  'tokenizer.json': 'b60b6b43406a48bf3638526314f3d232d97058bc93472ff2de930d43686fa441',
  'tokenizer_config.json': '3f5961b9ac86288cccdb97f32fb848d6187c78e1603958c53f3ea1f296b7d8a2',
  'onnx/model_quantized.onnx': '66fc00f5f29afcaff34092e1bdd20008ca3918265a82fb9695a551e510cc4ebc'
}
/** Names the vectors this model makes; change it together with the model. */
export const LOCAL_MODEL = `local_${NAME}_${REVISION.slice(0, 8)}`
/** Below this, two texts have nothing to do with each other. */
export const MIN_LOCAL_SCORE = 0.2

const directory = process.env.MUSE_MODELS_DIR || resolve(dirname(fileURLToPath(import.meta.url)), '../../../.models')
const home = resolve(directory, NAME)

async function sha256(path: string) {
  const hash = createHash('sha256')
  await pump(createReadStream(path), hash)
  return hash.digest('hex')
}

/** Downloads what is missing, and with `check` also what is damaged. A file only gets its name once it is complete and is the expected one. */
export async function fetchModel(check = false) {
  for (const [file, expected] of Object.entries(FILES)) {
    const path = resolve(home, file)
    if (await access(path).then(() => true, () => false) && (!check || await sha256(path) === expected)) continue
    console.log(`[search] Downloading ${file} for search by meaning…`)
    await mkdir(dirname(path), { recursive: true })
    const response = await fetch(`https://huggingface.co/${REPO}/resolve/${REVISION}/${file}`)
    if (!response.ok || !response.body) throw new Error(`Could not download the search model (${response.status}).`)
    const partial = `${path}.${process.pid}.part`
    await pump(Readable.fromWeb(response.body as any), createWriteStream(partial))
    if (await sha256(partial) !== expected) { await rm(partial); throw new Error(`The downloaded ${file} is not the expected file.`) }
    await rename(partial, path)
  }
}

let loading: Promise<FeatureExtractionPipeline> | null = null
function model() {
  return loading ??= (async () => {
    await fetchModel()
    const { env, pipeline } = await import('@huggingface/transformers')
    env.allowRemoteModels = false
    env.localModelPath = directory
    return await pipeline('feature-extraction', NAME, { dtype: 'q8', device: 'cpu' }) as FeatureExtractionPipeline
  })().catch(error => { loading = null; throw error }) // try again next time
}

const CHUNK = 450, MAX_CHUNKS = 40 // the model reads 128 tokens
/** Long texts in pieces the model can read whole, cut between sentences or words. */
export function chunks(text: string): string[] {
  const parts: string[] = []
  let rest = text.replace(/\s+/g, ' ').trim()
  while (rest.length > CHUNK && parts.length < MAX_CHUNKS - 1) {
    const window = rest.slice(0, CHUNK)
    const cut = Math.max(window.lastIndexOf('. '), window.lastIndexOf('! '), window.lastIndexOf('? '))
    const at = cut > CHUNK / 2 ? cut + 1 : window.lastIndexOf(' ') > CHUNK / 2 ? window.lastIndexOf(' ') : CHUNK
    parts.push(rest.slice(0, at)); rest = rest.slice(at).trim()
  }
  if (rest) parts.push(rest.slice(0, CHUNK))
  return parts
}

// One text at a time: parallel runs only fight over the same processor.
let queue: Promise<unknown> = Promise.resolve()
/** The whole text (the average of its pieces), then each piece of a long one, so a detail in it can be found. */
export function embedLocally(text: string): Promise<number[][]> {
  const run = queue.then(async () => {
    const extract = await model()
    const pieces = chunks(text)
    if (!pieces.length) pieces.push('empty')
    const vectors: number[][] = []
    for (const piece of pieces) {
      const { data } = await extract(piece, { pooling: 'mean', normalize: true })
      vectors.push(Array.from(data as Float32Array))
    }
    if (vectors.length === 1) return vectors
    const sum = vectors[0].map((_, index) => vectors.reduce((total, vector) => total + vector[index], 0))
    const length = Math.hypot(...sum) || 1
    return [sum.map(value => value / length), ...vectors]
  })
  queue = run.catch(() => {})
  return run
}
