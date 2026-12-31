export interface AiService { id: string; label: string; group: 'Popular' | 'More services' | 'On your own computer'; kind: string; baseUrl?: string }

const cloud = (id: string, label: string, group: AiService['group'], baseUrl: string): AiService => ({ id, label, group, kind: 'openai_compatible', baseUrl })

/** What "Add provider" offers. Most services speak OpenAI's format, so only their address differs. */
export const AI_SERVICES: AiService[] = [
  { id: 'gemini', label: 'Google Gemini', group: 'Popular', kind: 'gemini' },
  { id: 'openai', label: 'OpenAI', group: 'Popular', kind: 'openai' },
  { id: 'anthropic', label: 'Anthropic (Claude)', group: 'Popular', kind: 'anthropic' },
  cloud('openrouter', 'OpenRouter', 'Popular', 'https://openrouter.ai/api/v1'),
  cloud('groq', 'Groq', 'Popular', 'https://api.groq.com/openai/v1'),
  cloud('deepseek', 'DeepSeek', 'Popular', 'https://api.deepseek.com/v1'),
  cloud('mistral', 'Mistral', 'Popular', 'https://api.mistral.ai/v1'),
  cloud('xai', 'xAI (Grok)', 'Popular', 'https://api.x.ai/v1'),
  { id: 'ollama_cloud', label: 'Ollama Cloud', group: 'Popular', kind: 'ollama_cloud' },

  cloud('qwen', 'Alibaba (Qwen)', 'More services', 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1'),
  cloud('cerebras', 'Cerebras', 'More services', 'https://api.cerebras.ai/v1'),
  cloud('cohere', 'Cohere', 'More services', 'https://api.cohere.ai/compatibility/v1'),
  cloud('fireworks', 'Fireworks AI', 'More services', 'https://api.fireworks.ai/inference/v1'),
  cloud('huggingface', 'Hugging Face', 'More services', 'https://router.huggingface.co/v1'),
  cloud('minimax', 'MiniMax', 'More services', 'https://api.minimax.io/v1'),
  cloud('moonshot', 'Moonshot (Kimi)', 'More services', 'https://api.moonshot.ai/v1'),
  cloud('nvidia', 'NVIDIA', 'More services', 'https://integrate.api.nvidia.com/v1'),
  cloud('perplexity', 'Perplexity', 'More services', 'https://api.perplexity.ai/v1'),
  cloud('sambanova', 'SambaNova', 'More services', 'https://api.sambanova.ai/v1'),
  cloud('together', 'Together AI', 'More services', 'https://api.together.xyz/v1'),
  cloud('zai', 'Z.ai (GLM)', 'More services', 'https://api.z.ai/api/paas/v4'),
  { id: 'anthropic_compatible', label: 'Anthropic-compatible', group: 'More services', kind: 'anthropic_compatible' },

  { id: 'ollama_local', label: 'Ollama', group: 'On your own computer', kind: 'ollama_local' },
  cloud('lm_studio', 'LM Studio', 'On your own computer', 'http://localhost:1234/v1'),
  cloud('llama_cpp', 'llama.cpp', 'On your own computer', 'http://localhost:8080/v1'),
  cloud('vllm', 'vLLM', 'On your own computer', 'http://localhost:8000/v1'),
  { id: 'custom', label: 'Other server (OpenAI-compatible)', group: 'On your own computer', kind: 'openai_compatible' }
]
