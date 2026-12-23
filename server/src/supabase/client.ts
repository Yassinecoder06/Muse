import { createClient } from '@supabase/supabase-js'
import { env } from '../utils/env.js'
export const supabase = createClient(env.SUPABASE_URL, env.SUPABASE_SERVICE_ROLE_KEY, { auth: { persistSession: false, autoRefreshToken: false } })
export const authClient = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, { auth: { persistSession: false, autoRefreshToken: false } })

/** The row a repeated creation (same client-chosen id) already made. */
export async function existingRow(table: 'tasks' | 'events', id: string, userId: string) {
  const { data, error } = await supabase.from(table).select().eq('id', id).eq('user_id', userId).single()
  if (error) throw error
  return data
}
