import { db, sql } from '../db.js'
import { providerRepository } from './providers/repository.js'

export type AiUsageRecord = {
  userId: string
  provider: string
  model: string
  taskType?: string
  promptTokens: number
  candidateTokens: number
  totalTokens: number
}

export type GeminiDailyUsage = {
  provider: string
  requestsToday: number
  dailyLimit: number
  promptTokens: number
  candidateTokens: number
  totalTokens: number
  models: { name: string; requests: number; tokens: number }[]
  resetUtc: string
}

export const settings = {
  // The keys live with the providers added in Settings.
  getKey(userId: string) { return providerRepository.keyOfKind(userId, 'ollama_cloud') },
  getGeminiKey(userId: string) { return providerRepository.keyOfKind(userId, 'gemini') },

  // --- Usage Logging & Retrieval ---
  async logAiUsage(data: AiUsageRecord): Promise<void> {
    try {
      await db.from('ai_usage_logs').insert({
        user_id: data.userId,
        provider: data.provider,
        model: data.model,
        task_type: data.taskType || 'general',
        prompt_tokens: data.promptTokens,
        candidate_tokens: data.candidateTokens,
        total_tokens: data.totalTokens
      })
    } catch (err) {
      console.error('Failed to log AI usage:', err)
    }
  },

  async getAiDailyUsage(userId: string, provider = 'gemini'): Promise<GeminiDailyUsage> {
    return (await sql<{ usage: GeminiDailyUsage }>('select get_ai_daily_usage($1, $2) as usage', [userId, provider]))[0].usage
  }
}
