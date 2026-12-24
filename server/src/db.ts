import pg from 'pg'
import './utils/env.js' // loads .env: pg reads PGHOST, PGUSER, PGPASSWORD and PGDATABASE itself

const pool = new pg.Pool()
// An idle connection that drops (database restart) must not end the server.
pool.on('error', error => console.error('Database connection lost', error))

export async function sql<T = any>(text: string, params: unknown[] = []): Promise<T[]> {
  return (await pool.query(text, params)).rows
}

export const isDatabaseError = (error: unknown) => error instanceof pg.DatabaseError

type Result<Data> = { data: Data; error: any; count: number | null }
type Row = Record<string, unknown>
const quoted = pg.escapeIdentifier

/**
 * One query on one table; runs when awaited and never throws: check `error`.
 * Rows travel as JSON made and read by Postgres, so dates and times are ISO
 * text. Column lists and conditions are SQL: never build them from user input.
 */
class Query<Data = any[] | null> implements PromiseLike<Result<Data>> {
  private readonly table: string
  private params: unknown[] = []
  private conditions: string[] = []
  private sorting: string[] = []
  private paging = ''
  private change = ''
  private columns = ''
  private onlyCount = false
  private rows: 'all' | 'one' | 'one or none' = 'all'

  constructor(table: string) { this.table = `public.${quoted(table)}` }

  private bind(value: unknown) { return `$${this.params.push(value)}` }

  private columnsOf(rows: Row[]) {
    return [...new Set(rows.flatMap(row => Object.keys(row).filter(key => row[key] !== undefined)))].map(quoted)
  }

  select(columns = '*', options: { count?: 'exact'; head?: boolean } = {}) { this.columns = columns; this.onlyCount = !!options.head; return this }

  insert(values: Row | Row[]) {
    const rows = Array.isArray(values) ? values : [values]
    if (!rows.length) return this.where('false')
    const columns = this.columnsOf(rows).join(', ')
    this.change = `insert into ${this.table} (${columns}) select ${columns} from json_populate_recordset(null::${this.table}, ${this.bind(JSON.stringify(rows))})`
    return this
  }

  upsert(values: Row | Row[], { onConflict }: { onConflict: string }) {
    this.insert(values)
    const columns = this.columnsOf(Array.isArray(values) ? values : [values])
    if (columns.length) this.change += ` on conflict (${onConflict}) do update set ${columns.map(column => `${column} = excluded.${column}`).join(', ')}`
    return this
  }

  update(values: Row) {
    const columns = this.columnsOf([values]).join(', ')
    if (columns) this.change = `update ${this.table} set (${columns}) = (select ${columns} from json_populate_record(null::${this.table}, ${this.bind(JSON.stringify(values))}))`
    return this
  }

  delete() { this.change = `delete from ${this.table}`; return this }

  /** A condition in SQL, with ? for each value. */
  where(condition: string, ...values: unknown[]) { this.conditions.push(condition.replace(/\?/g, () => this.bind(values.shift()))); return this }
  eq(column: string, value: unknown) { return this.where(`${quoted(column)} = ?`, value) }
  neq(column: string, value: unknown) { return this.where(`${quoted(column)} <> ?`, value) }
  gt(column: string, value: unknown) { return this.where(`${quoted(column)} > ?`, value) }
  gte(column: string, value: unknown) { return this.where(`${quoted(column)} >= ?`, value) }
  lt(column: string, value: unknown) { return this.where(`${quoted(column)} < ?`, value) }
  lte(column: string, value: unknown) { return this.where(`${quoted(column)} <= ?`, value) }
  in(column: string, values: unknown[]) { return this.where(`${quoted(column)} = any(?)`, values) }
  is(column: string, _value: null) { return this.where(`${quoted(column)} is null`) }
  not(column: string, _operator: 'is', _value: null) { return this.where(`${quoted(column)} is not null`) }

  order(column: string, { ascending = true, nullsFirst = !ascending }: { ascending?: boolean; nullsFirst?: boolean } = {}) {
    this.sorting.push(`${quoted(column)} ${ascending ? 'asc' : 'desc'} nulls ${nullsFirst ? 'first' : 'last'}`)
    return this
  }
  limit(count: number) { this.paging = ` limit ${Number(count)}`; return this }
  range(from: number, to: number) { this.paging = ` offset ${Number(from)} limit ${Number(to) - Number(from) + 1}`; return this }
  single() { this.rows = 'one'; return this as unknown as Query<any> }
  maybeSingle() { this.rows = 'one or none'; return this as unknown as Query<any> }

  private async run(): Promise<Result<any>> {
    const filter = this.conditions.length ? ` where ${this.conditions.join(' and ')}` : ''
    const read = `${filter}${this.sorting.length ? ` order by ${this.sorting.join(', ')}` : ''}${this.paging}`
    try {
      if (this.onlyCount) return { data: null, error: null, count: (await sql(`select count(*)::int as count from ${this.table}${filter}`, this.params))[0].count }
      if (!this.columns) {
        if (this.change) await sql(this.change + filter, this.params)
        return { data: null, error: null, count: null }
      }
      const json = `select coalesce(json_agg(q), '[]') as data from`
      const [{ data }] = await sql<{ data: any[] }>(this.change
        ? `with changed as (${this.change}${filter} returning *) ${json} (select ${this.columns} from changed) q`
        : `${json} (select ${this.columns} from ${this.table}${read}) q`, this.params)
      if (this.rows === 'all') return { data, error: null, count: null }
      if (data.length > 1) throw new Error('Expected one row, found several.')
      if (!data.length && this.rows === 'one') return { data: null, error: Object.assign(new Error('Not found.'), { statusCode: 404 }), count: null }
      return { data: data[0] ?? null, error: null, count: null }
    } catch (error) { return { data: null, error, count: null } }
  }

  then<A = Result<Data>, B = never>(done?: ((value: Result<Data>) => A | PromiseLike<A>) | null, failed?: ((reason: unknown) => B | PromiseLike<B>) | null) { return this.run().then(done, failed) }
}

export const db = { from: (table: string) => new Query(table) }

/** The row a repeated creation (same client-chosen id) already made. */
export async function existingRow(table: 'tasks' | 'events', id: string, userId: string) {
  const { data, error } = await db.from(table).select().eq('id', id).eq('user_id', userId).single()
  if (error) throw error
  return data
}
