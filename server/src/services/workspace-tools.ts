import type { AgentActionCard, ToolExecutionResult } from './agent-tools.service.js'
import { agentPatch, describeElement, type AgentShape } from './boards/agent-shapes.js'
import { boards } from './boards/repository.js'
import { COLORS, LINK_KINDS, bounds, type LinkKind } from './boards/scene.js'
import { describeItems, itemRef, links, type Item, type ItemRef } from './link.service.js'
import { SEARCH_KINDS, vectors, type SearchKind } from './vector.service.js'
import { env } from '../utils/env.js'

// Tools for boards, links and searching everything, for Bip and MCP clients.

const KIND = { type: 'STRING', enum: [...LINK_KINDS], description: 'What it is. Alarms are tasks or events. "day" is a calendar day, its id is YYYY-MM-DD.' }
const COLOR_HELP = `${COLORS.join(', ')} or #rrggbb`
const SHAPE_PROPERTIES = {
  type: { type: 'STRING', enum: ['rectangle', 'ellipse', 'diamond', 'text', 'title', 'sticky', 'arrow', 'line', 'freehand', 'card', 'image'], description: 'sticky = a coloured note with text; card = a live view of a Muse item; freehand = pen strokes' },
  id: { type: 'STRING', description: 'A short name you choose, such as "api". Arrows and later changes use it.' },
  text: { type: 'STRING', description: 'Text inside a shape, of a text, or on an arrow' },
  x: { type: 'NUMBER', description: 'Left edge in pixels; y grows downwards. Leave x and y out to get a tidy layout that follows the arrows.' },
  y: { type: 'NUMBER', description: 'Top edge in pixels' },
  width: { type: 'NUMBER', description: 'Leave out to fit the text' },
  height: { type: 'NUMBER', description: 'Leave out to fit the text' },
  from: { type: 'STRING', description: 'Arrow or line: id of the shape it starts at' },
  to: { type: 'STRING', description: 'Arrow or line: id of the shape it ends at' },
  points: { type: 'ARRAY', items: { type: 'ARRAY', items: { type: 'NUMBER' } }, description: 'Freehand, or a free line or arrow: [[x, y], …]' },
  color: { type: 'STRING', description: `Outline and text: ${COLOR_HELP}` },
  fill: { type: 'STRING', description: `Inside: ${COLOR_HELP}, or none` },
  font_size: { type: 'NUMBER', description: 'Default 20' },
  item: { type: 'OBJECT', properties: { kind: { type: 'STRING', enum: ['note', 'board', 'task', 'event'] }, id: { type: 'STRING' } }, description: 'Card: the Muse item it shows. The board is linked to it.' },
  image_id: { type: 'STRING', description: 'Image: id of an image in Muse' }
}
const SHAPES = { type: 'ARRAY', items: { type: 'OBJECT', properties: SHAPE_PROPERTIES, required: ['type'] } }

export const workspaceToolDeclarations = [
  {
    name: 'create_board',
    description: 'Create a hand-drawn whiteboard: diagram, mind map, flow chart, sketch, plan. Give all shapes at once. Example: shapes [{"type":"rectangle","id":"web","text":"Web app"},{"type":"rectangle","id":"api","text":"API"},{"type":"arrow","from":"web","to":"api","text":"HTTPS"}].',
    parameters: { type: 'OBJECT', properties: { title: { type: 'STRING', description: 'Name of the board' }, shapes: { ...SHAPES, description: 'What to draw, back to front' } }, required: ['title'] }
  },
  {
    name: 'draw_on_board',
    description: 'Draw on an existing board: add shapes, change some, or remove some. The user sees it live. Call read_board first to learn the ids and what is where.',
    parameters: {
      type: 'OBJECT',
      properties: {
        id: { type: 'STRING', description: 'The UUID of the board' },
        add: { ...SHAPES, description: 'New shapes. Arrows may join new and existing shapes.' },
        update: { ...SHAPES, items: { ...SHAPES.items, required: ['id'] }, description: 'Changed shapes: the id and only what changes' },
        remove: { type: 'ARRAY', items: { type: 'STRING' }, description: 'Ids of shapes to erase' },
        title: { type: 'STRING', description: 'New name of the board' }
      },
      required: ['id']
    }
  },
  {
    name: 'read_board',
    description: 'Read a board: every shape with its id, position and text, and what the board is linked to.',
    parameters: { type: 'OBJECT', properties: { id: { type: 'STRING', description: 'The UUID of the board' } }, required: ['id'] }
  },
  { name: 'list_boards', description: 'List the user\'s whiteboards, last changed first.', parameters: { type: 'OBJECT', properties: {} } },
  {
    name: 'delete_board',
    description: 'Delete a whiteboard and its links.',
    parameters: { type: 'OBJECT', properties: { id: { type: 'STRING', description: 'The UUID of the board' } }, required: ['id'] }
  },
  {
    name: 'link_items',
    description: 'Connect any two items: note, board, one shape on a board, task or alarm, calendar event, calendar day. Both then show each other.',
    parameters: {
      type: 'OBJECT',
      properties: {
        from_kind: KIND, from_id: { type: 'STRING', description: 'UUID, or YYYY-MM-DD for a day' },
        to_kind: KIND, to_id: { type: 'STRING', description: 'UUID, or YYYY-MM-DD for a day' },
        element_id: { type: 'STRING', description: 'Optional: the shape on the board that is meant, from read_board' }
      },
      required: ['from_kind', 'from_id', 'to_kind', 'to_id']
    }
  },
  {
    name: 'unlink_items',
    description: 'Remove a link between two items. The items stay. Get the link_id from get_links.',
    parameters: { type: 'OBJECT', properties: { link_id: { type: 'STRING' } }, required: ['link_id'] }
  },
  {
    name: 'get_links',
    description: 'What an item is connected to.',
    parameters: { type: 'OBJECT', properties: { kind: KIND, id: { type: 'STRING', description: 'UUID, or YYYY-MM-DD for a day' } }, required: ['kind', 'id'] }
  },
  {
    name: 'search_everything',
    description: 'Search notes, boards, tasks and calendar events together, by words and by meaning. Use it to find the ids of items to link.',
    parameters: {
      type: 'OBJECT',
      properties: { query: { type: 'STRING' }, kinds: { type: 'ARRAY', items: { type: 'STRING', enum: [...SEARCH_KINDS] }, description: 'Only these kinds; default all' } },
      required: ['query']
    }
  }
]

const NAMES = new Set(workspaceToolDeclarations.map(tool => tool.name))
export const isWorkspaceTool = (name: string) => NAMES.has(name)

/** Which kinds an MCP connection may see. No scopes = Bip, who may see all. */
export function visibleKinds(scopes?: readonly string[]): Set<LinkKind> {
  if (!scopes) return new Set(LINK_KINDS)
  return new Set(LINK_KINDS.filter(kind => scopes.includes(kind === 'task' ? 'tasks' : kind === 'event' || kind === 'day' ? 'calendar' : 'notes:read')))
}

const itemView = ({ kind, id, title, when, time, done, rings }: Item) => ({ kind, id, title, ...(when ? { when } : {}), ...(time ? { time } : {}), ...(done !== undefined ? { done } : {}), ...(rings ? { rings } : {}) })
const boardUrl = (id: string) => `${env.PUBLIC_URL.replace(/\/+$/, '')}/board/${id}`
const boardCard = (id: string, title: string, count: number): AgentActionCard => ({ type: 'board', id, title: title || 'Untitled board', contentSnippet: `${count} ${count === 1 ? 'shape' : 'shapes'}`, data: { id, title } })
const list = (value: unknown): any[] => Array.isArray(value) ? value : value === undefined || value === null ? [] : [value]

export async function executeWorkspaceTool(
  userId: string, name: string, args: Record<string, any>,
  { zone, confirmed, scopes, confirm }: { zone: string; confirmed?: boolean; scopes?: readonly string[]; confirm: (target: { id: string; title: string; itemType: string; status: string }) => ToolExecutionResult }
): Promise<ToolExecutionResult> {
  const kinds = visibleKinds(scopes)
  const done = (result: Record<string, unknown>, actionCard?: AgentActionCard): ToolExecutionResult => ({ toolName: name, args, result, ...(actionCard ? { actionCard } : {}) })
  const refOf = (kind: unknown, id: unknown): ItemRef => {
    const parsed = itemRef.safeParse({ kind, id: String(id ?? '').trim() })
    if (!parsed.success) throw new Error(`"${kind}" with id "${id}" is not an item. Use one of ${LINK_KINDS.join(', ')} with its UUID (YYYY-MM-DD for a day).`)
    if (!kinds.has(parsed.data.kind)) throw new Error(`This connection has no permission for ${parsed.data.kind === 'day' ? 'the calendar' : `${parsed.data.kind}s`}.`)
    return parsed.data
  }
  /** Cards may only show items this connection could read itself. */
  const checkCards = async (shapes: AgentShape[]) => {
    const refs = shapes.filter(shape => shape?.item).map(shape => refOf(shape.item.kind, shape.item.id))
    const found = await describeItems(userId, refs, zone)
    for (const ref of refs) if (!found.has(`${ref.kind}:${ref.id}`)) throw new Error(`There is no ${ref.kind} with id ${ref.id}.`)
  }
  const boardId = () => refOf('board', args.id).id

  switch (name) {
    case 'create_board': {
      const title = String(args.title ?? '').trim().slice(0, 300) || 'Untitled board', shapes = list(args.shapes)
      await checkCards(shapes)
      agentPatch([], shapes) // reports mistakes before there is a board
      let board = await boards.create(userId, title)
      if (shapes.length) board = await boards.change(userId, board.id, now => agentPatch(now, shapes).patch)
      vectors.wake()
      return done({ success: true, id: board.id, title, url: boardUrl(board.id), shapes: board.elements.map(describeElement) }, boardCard(board.id, title, board.elements.length))
    }
    case 'draw_on_board': {
      const id = boardId(), add = list(args.add), update = list(args.update), remove = list(args.remove).map(String)
      const title = typeof args.title === 'string' && args.title.trim() ? args.title.trim().slice(0, 300) : null
      if (!add.length && !update.length && !remove.length && !title) throw new Error('Nothing to draw was given. Use add, update or remove.')
      await checkCards([...add, ...update])
      let changed: string[] = []
      let board = await boards.get(userId, id)
      if (board.deleted_at) throw new Error('That board is in the trash.')
      if (add.length || update.length || remove.length) board = await boards.change(userId, id, now => { const { patch } = agentPatch(now, add, update, remove); changed = patch.put.map(e => e.id); return patch })
      if (title) board = { ...await boards.rename(userId, id, title) }
      vectors.wake()
      return done({ success: true, id, title: board.title, url: boardUrl(id), changed: board.elements.filter(e => changed.includes(e.id)).map(describeElement), removed: remove }, boardCard(id, board.title, board.elements.length))
    }
    case 'read_board': {
      const board = await boards.get(userId, boardId())
      const joined = (await links.of(userId, { kind: 'board', id: board.id }, zone)).filter(link => kinds.has(link.item.kind))
      const boxes = board.elements.map(bounds)
      const area = boxes.length ? { left: Math.round(Math.min(...boxes.map(b => b.x))), top: Math.round(Math.min(...boxes.map(b => b.y))), right: Math.round(Math.max(...boxes.map(b => b.x + b.w))), bottom: Math.round(Math.max(...boxes.map(b => b.y + b.h))) } : null
      const refs = board.elements.flatMap(e => e.type === 'card' && kinds.has(e.ref.kind) ? [e.ref] : [])
      const shown = await describeItems(userId, refs, zone)
      return done({
        id: board.id, title: board.title, url: boardUrl(board.id), updated_at: board.updated_at, area,
        shapes: board.elements.map(e => { const item = e.type === 'card' ? shown.get(`${e.ref.kind}:${e.ref.id}`) : null; return { ...describeElement(e), ...(item ? { shows: itemView(item) } : {}) } }),
        links: joined.map(link => ({ link_id: link.id, ...itemView(link.item), ...(link.element_id ? { element_id: link.element_id } : {}) }))
      })
    }
    case 'list_boards': {
      const all = await boards.list(userId)
      return done({ count: all.length, boards: all.slice(0, 50).map(board => ({ id: board.id, title: board.title || 'Untitled board', shapes: board.elements.length, updated_at: board.updated_at, url: boardUrl(board.id) })) })
    }
    case 'delete_board': {
      const board = await boards.get(userId, boardId()), title = board.title || 'Untitled board'
      if (!confirmed) return confirm({ id: board.id, title, itemType: 'Board', status: 'Delete' })
      await boards.deleteForever(userId, board.id)
      return done({ success: true, id: board.id, title, message: `Deleted the board "${title}".` }, { type: 'item_deleted', id: board.id, title, category: 'board', itemType: 'Board', status: 'Board deleted', data: { id: board.id, title, itemType: 'Board', status: 'Board deleted' } })
    }
    case 'link_items': {
      const { id, items } = await links.add(userId, refOf(args.from_kind, args.from_id), refOf(args.to_kind, args.to_id), zone, args.element_id ? String(args.element_id) : null)
      return done({ success: true, link_id: id, message: `Linked "${items[0].title}" and "${items[1].title}".`, items: items.map(itemView) })
    }
    case 'unlink_items': {
      if (!await links.remove(userId, String(args.link_id))) throw new Error('There is no link with that id. Use get_links to find it.')
      return done({ success: true, message: 'The link was removed. Both items are still there.' })
    }
    case 'get_links': {
      const ref = refOf(args.kind, args.id)
      const item = (await describeItems(userId, [ref], zone)).get(`${ref.kind}:${ref.id}`)
      if (!item) throw new Error(`There is no ${ref.kind} with id ${ref.id}.`)
      const joined = (await links.of(userId, ref, zone)).filter(link => kinds.has(link.item.kind))
      return done({ item: itemView(item), count: joined.length, links: joined.map(link => ({ link_id: link.id, ...itemView(link.item), ...(link.element_id ? { element_id: link.element_id } : {}) })) })
    }
    case 'search_everything': {
      const query = String(args.query ?? '').trim().slice(0, 500)
      if (!query) throw new Error('Search query cannot be empty.')
      const asked = list(args.kinds).filter((kind): kind is SearchKind => SEARCH_KINDS.includes(kind))
      const allowed = (asked.length ? asked : SEARCH_KINDS).filter(kind => kinds.has(kind))
      const hits = await vectors.searchEverything(userId, query, { kinds: allowed, limit: 15, zone })
      return done({ count: hits.length, results: hits.map(hit => ({ ...itemView(hit), ...(hit.snippet ? { snippet: hit.snippet } : {}), found_by: hit.match })) })
    }
  }
  throw new Error(`Unknown tool: ${name}`)
}
