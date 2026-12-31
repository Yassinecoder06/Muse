import { embedLocally, fetchModel } from '../services/providers/local-embedding.js'

// Downloads the search model and tries it. The Docker build runs this once.
await fetchModel(true)
const [vector] = await embedLocally('Muse')
console.log(`Search model ready (${vector.length} dimensions).`)
process.exit(0)
