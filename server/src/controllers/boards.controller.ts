import type { NextFunction, Request, Response } from 'express'
import { z } from 'zod'
import { boards } from '../services/boards/repository.js'
import { patchSchema } from '../services/boards/scene.js'
import { describeItems, itemRef, links } from '../services/link.service.js'
import { SEARCH_KINDS, vectors, type SearchKind } from '../services/vector.service.js'
import { requestTimezone } from '../utils/timezone.js'

const id = (value: unknown) => z.string().uuid().parse(value)
const title = z.string().max(300)
type Handler = (req: Request, res: Response, userId: string) => Promise<unknown>
const handle = (run: Handler) => async (req: Request, res: Response, next: NextFunction) => { try { await run(req, res, req.userId!) } catch (error) { next(error) } }

export const listBoards = handle(async (req, res, userId) => res.json(req.query.fields === 'meta' ? await boards.names(userId) : await boards.list(userId, req.query.scope === 'trash' ? 'trash' : 'all')))
export const createBoard = handle(async (req, res, userId) => {
  const body = z.object({ id: z.string().uuid().optional(), title: title.default('') }).parse(req.body)
  res.status(201).json(await boards.create(userId, body.title, body.id))
})
/** `?since=<revision>` answers 204 while nothing has changed, so an open board can ask often. */
export const getBoard = handle(async (req, res, userId) => {
  const boardId = id(req.params.id)
  if (req.query.since !== undefined) {
    const { revision } = await boards.revision(userId, boardId)
    if (revision === Number(req.query.since)) return res.status(204).end()
  }
  res.json(await boards.get(userId, boardId))
})
export const renameBoard = handle(async (req, res, userId) => res.json(await boards.rename(userId, id(req.params.id), title.parse(req.body?.title))))
export const patchBoard = handle(async (req, res, userId) => {
  const patch = patchSchema.parse(req.body)
  const board = await boards.change(userId, id(req.params.id), () => patch)
  res.json({ revision: board.revision, updated_at: board.updated_at })
})
export const trashBoard = handle(async (req, res, userId) => { await boards.setTrashed(userId, id(req.params.id), true); res.status(204).end() })
export const restoreBoard = handle(async (req, res, userId) => { await boards.setTrashed(userId, id(req.params.id), false); res.status(204).end() })
export const deleteBoard = handle(async (req, res, userId) => { await boards.deleteForever(userId, id(req.params.id)); res.status(204).end() })

export const listLinks = handle(async (req, res, userId) => res.json(await links.of(userId, itemRef.parse(req.query), requestTimezone(req))))
export const addLink = handle(async (req, res, userId) => {
  const body = z.object({ from: itemRef, to: itemRef, element_id: z.string().max(64).nullish() }).parse(req.body)
  res.status(201).json(await links.add(userId, body.from, body.to, requestTimezone(req), body.element_id))
})
export const removeLink = handle(async (req, res, userId) => { await links.remove(userId, String(req.params.id)); res.status(204).end() })
/** Titles and times for the cards on a board. */
export const readItems = handle(async (req, res, userId) => {
  const { items } = z.object({ items: z.array(itemRef).max(500) }).parse(req.body)
  res.json([...(await describeItems(userId, items, requestTimezone(req))).values()])
})
export const searchAll = handle(async (req, res, userId) => {
  const query = z.string().trim().min(1).max(200).parse(req.query.q)
  const asked = String(req.query.kinds ?? '').split(',').filter((kind): kind is SearchKind => (SEARCH_KINDS as readonly string[]).includes(kind))
  res.json(await vectors.searchEverything(userId, query, { kinds: asked.length ? asked : SEARCH_KINDS, zone: requestTimezone(req) }))
})
