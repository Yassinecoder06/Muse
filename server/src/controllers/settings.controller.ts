import type { Request, Response, NextFunction } from 'express'
import { settings } from '../services/settings.repository.js'

const user = (req: Request) => req.userId!

export async function getSettings(req: Request, res: Response, next: NextFunction) {
  try {
    const userId = user(req)
    const [hasGeminiKey, hasOllamaKey] = (await Promise.all([settings.getGeminiKey(userId), settings.getKey(userId)])).map(Boolean)
    res.json({
      hasApiKey: hasGeminiKey || hasOllamaKey,
      hasGeminiKey,
      hasOllamaKey,
      activeProvider: hasGeminiKey ? 'gemini' : (hasOllamaKey ? 'ollama' : 'local')
    })
  } catch (error) { next(error) }
}
