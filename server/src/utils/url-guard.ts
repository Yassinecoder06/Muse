import { URL } from 'url';
import dns from 'dns/promises';
import net from 'net';
import { env } from './env.js';

const PRIVATE_IPV4_RANGES = [
  /^127\./,
  /^10\./,
  /^192\.168\./,
  /^169\.254\./,
  /^172\.(1[6-9]|2[0-9]|3[0-1])\./,
  /^0\./,
];

export function isPrivateIP(ip: string): boolean {
  if (net.isIPv4(ip)) return PRIVATE_IPV4_RANGES.some((r) => r.test(ip));
  if (net.isIPv6(ip)) {
    const norm = ip.toLowerCase();
    return norm === '::1' || norm.startsWith('fc') || norm.startsWith('fd') || norm.startsWith('fe80:') || norm.startsWith('::ffff:127.');
  }
  return true;
}

export async function assertSafeExternalUrl(rawUrl: string): Promise<URL> {
  const parsed = new URL(rawUrl);
  if (!['http:', 'https:'].includes(parsed.protocol)) {
    throw new Error(`Disallowed protocol: ${parsed.protocol}`);
  }
  const host = parsed.hostname.toLowerCase();
  if (
    host === 'localhost' ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    ['qdrant', 'ollama', 'ollama-bridge', 'supabase', 'kong', 'postgres'].includes(host)
  ) {
    throw new Error('Internal host access blocked (SSRF protection).');
  }
  const records = await dns.lookup(host, { all: true });
  if (!records.length || records.some((r) => isPrivateIP(r.address))) {
    throw new Error('DNS resolved to private IP (SSRF protection).');
  }
  return parsed;
}

// Addresses the owner types in Settings (AI servers, ntfy). Private addresses
// are allowed on purpose (llama.cpp, LM Studio, vLLM or Ollama on the LAN), but
// Muse's own internal services must not become reachable through this.
const INTERNAL_HOSTS = new Set(['db', 'postgres', 'kong', 'rest', 'auth', 'realtime', 'storage', 'meta', 'studio', 'qdrant', 'server', 'nginx', 'supabase', 'mailer-templates', 'migrate']);

const badUrl = (message: string) => Object.assign(new Error(message), { statusCode: 400 });

export function normalizeBaseUrl(raw: string | null | undefined, kind?: string): string | null {
  if (!raw?.trim()) return null;
  let url: URL;
  try { url = new URL(raw.trim()); } catch { throw badUrl('That base URL is not a valid address.'); }
  if (!['http:', 'https:'].includes(url.protocol)) throw badUrl('The address must start with http:// or https://.');
  if (INTERNAL_HOSTS.has(url.hostname.toLowerCase())) throw badUrl('That address belongs to Muse itself.');
  if (kind === 'openai_compatible') {
    url.pathname = url.pathname.replace(/\/(chat\/completions|models)\/?$/, '');
    if (url.pathname === '/') url.pathname = '/v1'; // every OpenAI-style server mounts its API there
  }
  return url.toString().replace(/\/+$/, '');
}

/** Inside Docker, "localhost" is Muse's own container; the owner means the host machine. */
export function reachableUrl(raw: string, gateway = env.HOST_GATEWAY): string {
  if (!raw || !gateway) return raw;
  const url = new URL(raw);
  if (!['localhost', '127.0.0.1', '[::1]'].includes(url.hostname)) return raw;
  url.hostname = gateway;
  return url.toString().replace(/\/+$/, '');
}
