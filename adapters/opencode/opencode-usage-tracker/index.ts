import { Plugin } from "@opencode/plugin"
import type { Context } from "@opencode/plugin/promise/plugin"

const CONSOLE_API = "https://opencode.ai/console/api/v2"
const CACHE_TTL_MS = 5 * 60_000
const REQUEST_TIMEOUT_MS = 20_000

const RANGES = ["7d", "30d", "90d"] as const
type Range = (typeof RANGES)[number]

type CredentialMetadata = {
  accountID?: string
  email?: string
  orgID?: string
  orgName?: string
  server?: string
}

type Auth = {
  token: string
  kind: "session" | "api-key"
  metadata: CredentialMetadata
}

type UsageRow = {
  day: string
  userType: string
  userID: string
  userName: string
  provider: string
  model: string
  requests: number
  input: number
  output: number
  cacheRead: number
  cacheWrite: number
  cost: number
}

type Workspace = {
  id: string
  name?: string
  usageURL: string
}

type Snapshot = {
  fetchedAt: number
  workspace: Workspace
  account?: { id?: string; email?: string; role?: string }
  rows: UsageRow[]
}

type Totals = {
  requests: number
  input: number
  output: number
  cacheRead: number
  cacheWrite: number
  tokens: number
  cost: number
}

export class UsageError extends Error {}

const cache = new Map<Range, Snapshot>()
const inflight = new Map<Range, Promise<Snapshot>>()

export default Plugin.define({
  id: "opencode-usage",
  async setup(ctx) {
    await ctx.tool.transform((editor) => {
      editor.namespace({
        name: "console",
        description: "OpenCode Console account, workspace, and usage",
      })
      editor.add({
        name: "usage",
        description:
          "Show OpenCode Console usage (requests, tokens, cost, models, members) for the signed-in workspace, and the organization the account belongs to.",
        input: {
          type: "object",
          properties: {
            range: {
              type: "string",
              enum: [...RANGES],
              description: "UTC day range to report. Defaults to 7d.",
            },
            refresh: {
              type: "boolean",
              description: "Bypass the five minute cache.",
            },
          },
          additionalProperties: false,
        },
        options: { namespace: "console", codemode: true },
        execute: async (input, context) => {
          const value = (input ?? {}) as { range?: Range; refresh?: boolean }
          try {
            const report = await buildReport(ctx, value.range ?? "7d", value.refresh === true, context.signal)
            return { content: report }
          } catch (error) {
            return { content: errorMarkdown(error) }
          }
        },
      })
    })

    await ctx.command.transform((editor) => {
      editor.add({
        name: "usage",
        description: "Show OpenCode Console usage and your signed-in organization",
        execute: async ({ sessionID, prompt }) => {
          const text = typeof prompt?.text === "string" ? prompt.text : ""
          const match = text.match(/\b(7d|30d|90d)\b/)
          const range = (match?.[1] as Range | undefined) ?? "7d"
          let body: string
          try {
            body = await buildReport(ctx, range, false)
          } catch (error) {
            body = errorMarkdown(error)
          }
          await ctx.session.synthetic({ sessionID, text: body })
        },
      })
    })
  },
})

async function buildReport(ctx: Context, range: Range, refresh: boolean, signal?: AbortSignal): Promise<string> {
  const snapshot = await loadSnapshot(ctx, range, refresh, signal)
  return renderReport(snapshot, range)
}

async function loadSnapshot(ctx: Context, range: Range, refresh: boolean, signal?: AbortSignal): Promise<Snapshot> {
  const cached = cache.get(range)
  if (!refresh && cached && Date.now() - cached.fetchedAt < CACHE_TTL_MS) return cached

  const running = inflight.get(range)
  if (running && !refresh) return running

  const task = fetchSnapshot(ctx, range, signal)
    .then((snapshot) => {
      cache.set(range, snapshot)
      return snapshot
    })
    .finally(() => inflight.delete(range))

  inflight.set(range, task)
  return task
}

async function fetchSnapshot(ctx: Context, range: Range, signal?: AbortSignal): Promise<Snapshot> {
  const auth = await resolveAuth(ctx)
  const [me, csv] = await Promise.all([
    getJSON(auth.token, "/me", signal).catch((error) => {
      if (error instanceof UsageError && /not authorized|401|403/i.test(error.message)) throw error
      return undefined
    }),
    getText(auth.token, `/usage/export?range=${range}`, signal),
  ])

  const workspace = workspaceFrom(me, auth.metadata)
  const rows = parseUsageCsv(csv)
  const account = accountFrom(me, auth.metadata)

  return { fetchedAt: Date.now(), workspace, account, rows }
}

async function resolveAuth(ctx: Context): Promise<Auth> {
  let connection: Awaited<ReturnType<Context["integration"]["connection"]["active"]>>
  try {
    connection = await ctx.integration.connection.active("opencode")
  } catch (error) {
    throw new UsageError(`Could not read the OpenCode account connection: ${messageOf(error)}`)
  }

  if (!connection) {
    const envKey = process.env.OPENCODE_API_KEY
    if (envKey) {
      return { token: envKey, kind: "api-key", metadata: {} }
    }
    throw new UsageError(
      "No OpenCode account is connected. Run `opencode auth login`, choose OpenCode, and sign in. An OPENCODE_API_KEY also works.",
    )
  }

  if (connection.type === "env") {
    const name = typeof connection.name === "string" ? connection.name : "OPENCODE_API_KEY"
    const value = process.env[name]
    if (!value) {
      throw new UsageError(`The OpenCode connection reads ${name}, but it is not set.`)
    }
    return { token: value, kind: "api-key", metadata: {} }
  }

  if (connection.type !== "credential") {
    throw new UsageError("The active OpenCode connection cannot be used to read usage.")
  }

  const credential = await ctx.integration.connection.resolve(connection)
  if (!credential) {
    throw new UsageError("The OpenCode account credential could not be read. Sign in again with `opencode auth login`.")
  }

  const metadata = (credential.metadata ?? {}) as CredentialMetadata

  if (credential.type === "key" && typeof credential.key === "string") {
    return { token: credential.key, kind: "api-key", metadata }
  }

  if (credential.type === "oauth" && typeof credential.access === "string") {
    return { token: credential.access, kind: "session", metadata }
  }

  throw new UsageError("The OpenCode account credential has no usable token. Sign in again with `opencode auth login`.")
}

async function getJSON(token: string, path: string, signal?: AbortSignal): Promise<any> {
  const response = await request(token, path, signal)
  return response.json()
}

async function getText(token: string, path: string, signal?: AbortSignal): Promise<string> {
  const response = await request(token, path, signal)
  return response.text()
}

async function request(token: string, path: string, signal?: AbortSignal): Promise<Response> {
  const url = path.startsWith("http") ? path : `${CONSOLE_API}${path}`
  const attempt = async (): Promise<Response> => {
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(new Error("Request timed out")), REQUEST_TIMEOUT_MS)
    const onAbort = () => controller.abort(signal?.reason)
    signal?.addEventListener("abort", onAbort, { once: true })
    try {
      const response = await fetch(url, {
        headers: {
          authorization: `Bearer ${token}`,
          accept: path.includes("usage/export") ? "text/csv" : "application/json",
          "user-agent": "opencode-usage-tracker",
        },
        signal: controller.signal,
      })
      return response
    } finally {
      clearTimeout(timer)
      signal?.removeEventListener("abort", onAbort)
    }
  }

  let response = await attempt()

  if (response.status === 429) {
    const retry = Number(response.headers.get("retry-after") ?? "1")
    const waitMs = Number.isFinite(retry) && retry > 0 ? Math.min(retry, 10) * 1000 : 1000
    await sleep(waitMs)
    response = await attempt()
  }

  if (!response.ok) {
    throw await failure(response)
  }

  return response
}

async function failure(response: Response): Promise<UsageError> {
  const status = response.status
  let code = ""
  let message = ""
  let hint = ""
  try {
    const data: any = await response.json()
    code = data?.error?.code ?? ""
    message = data?.error?.message ?? ""
    hint = data?.error?.hint ?? ""
  } catch {
    // CSV endpoints return text errors, and an empty body is possible.
  }

  const detail = [message, hint].filter(Boolean).join(" ")

  if (status === 401) {
    return new UsageError(
      "OpenCode rejected the sign-in token (401). Sign in again with `opencode auth login` → OpenCode.",
    )
  }
  if (status === 403) {
    return new UsageError(
      `This credential cannot read workspace usage (403${code ? ` ${code}` : ""}). ${detail || "Usage export needs an owner or admin account, or a key with Usage › Read."}`.trim(),
    )
  }
  if (status === 503) {
    return new UsageError("OpenCode Console usage totals are not available yet (503). Try again shortly.")
  }
  return new UsageError(`OpenCode Console request failed (${status}${code ? ` ${code}` : ""}). ${detail}`.trim())
}

function workspaceFrom(me: any, metadata: CredentialMetadata): Workspace {
  const workspace = me?.workspace
  const id = workspace?.id ?? metadata.orgID ?? "unknown"
  const name = workspace?.name ?? metadata.orgName
  return {
    id,
    name,
    usageURL: `https://opencode.ai/console/${id}/activity/overview`,
  }
}

function accountFrom(me: any, metadata: CredentialMetadata) {
  const user = me?.credential?.user ?? me?.credential?.member
  return {
    id: user?.id ?? metadata.accountID,
    email: user?.email ?? metadata.email,
    role: me?.effective_role,
  }
}

function parseUsageCsv(text: string): UsageRow[] {
  const table = parseCsv(text)
  if (table.length === 0) return []

  const header = table[0].map((cell) => cell.trim())
  const index = new Map(header.map((name, i) => [name, i]))
  const rows: UsageRow[] = []

  const cell = (row: string[], name: string): string => {
    const i = index.get(name)
    return i === undefined ? "" : (row[i] ?? "")
  }
  const number = (row: string[], name: string): number => {
    const value = Number(cell(row, name))
    return Number.isFinite(value) ? value : 0
  }

  for (let i = 1; i < table.length; i++) {
    const row = table[i]
    if (row.length === 0 || row.every((part) => part === "")) continue
    rows.push({
      day: cell(row, "day"),
      userType: cell(row, "user_type"),
      userID: cell(row, "user_id"),
      userName: cell(row, "user_name"),
      provider: cell(row, "provider"),
      model: cell(row, "model"),
      requests: number(row, "requests"),
      input: number(row, "input_tokens"),
      output: number(row, "output_tokens"),
      cacheRead: number(row, "cache_read_tokens"),
      cacheWrite: number(row, "cache_write_5m_tokens") + number(row, "cache_write_1h_tokens"),
      cost: number(row, "cost_usd"),
    })
  }

  return rows
}

function parseCsv(text: string): string[][] {
  const rows: string[][] = []
  let row: string[] = []
  let field = ""
  let quoted = false

  for (let i = 0; i < text.length; i++) {
    const char = text[i]

    if (quoted) {
      if (char === '"') {
        if (text[i + 1] === '"') {
          field += '"'
          i++
        } else {
          quoted = false
        }
      } else {
        field += char
      }
      continue
    }

    if (char === '"') {
      quoted = true
    } else if (char === ",") {
      row.push(field)
      field = ""
    } else if (char === "\n") {
      row.push(field)
      field = ""
      rows.push(row)
      row = []
    } else if (char !== "\r") {
      field += char
    }
  }

  if (field !== "" || row.length > 0) {
    row.push(field)
    rows.push(row)
  }

  return rows
}

function renderReport(snapshot: Snapshot, range: Range): string {
  const { workspace, account, rows } = snapshot
  const totals = total(rows)
  const lines: string[] = []

  lines.push(`## OpenCode usage — ${workspace.name ?? workspace.id}`)
  lines.push("")
  lines.push(`- **Organization:** ${workspace.name ?? "(unnamed)"} \`${workspace.id}\``)
  if (account?.email) {
    const role = account.role ? ` · ${account.role}` : ""
    lines.push(`- **Signed in as:** ${account.email}${role}`)
  }
  lines.push(`- **Console:** ${workspace.usageURL}`)
  lines.push(`- **Range:** last ${range === "7d" ? "7 days" : range === "30d" ? "30 days" : "90 days"} (UTC)`)
  lines.push(`- **Updated:** ${new Date(snapshot.fetchedAt).toISOString().replace("T", " ").replace(/\.\d+Z$/, " UTC")}`)
  lines.push("")

  if (rows.length === 0) {
    lines.push("_No usage was recorded in this range._")
    return lines.join("\n")
  }

  lines.push("### Totals")
  lines.push("")
  lines.push("| Requests | Input | Output | Cache read | Cache write | Total tokens | Cost |")
  lines.push("| ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
  lines.push(
    `| ${int(totals.requests)} | ${tokens(totals.input)} | ${tokens(totals.output)} | ${tokens(totals.cacheRead)} | ${tokens(totals.cacheWrite)} | ${tokens(totals.tokens)} | ${usd(totals.cost)} |`,
  )
  lines.push("")

  const days = groupBy(rows, (row) => row.day)
  const dayTotals = [...days.entries()]
    .map(([day, group]) => ({ day, ...total(group) }))
    .sort((a, b) => (a.day < b.day ? 1 : -1))

  lines.push("### By day")
  lines.push("")
  if (dayTotals.length > 31) {
    lines.push(`_Showing the latest 31 of ${dayTotals.length} days._`)
    lines.push("")
  }
  lines.push("| Day | Requests | Tokens | Cost |")
  lines.push("| --- | ---: | ---: | ---: |")
  for (const day of dayTotals.slice(0, 31)) {
    lines.push(`| ${day.day} | ${int(day.requests)} | ${tokens(day.tokens)} | ${usd(day.cost)} |`)
  }
  lines.push("")

  const models = groupBy(rows, (row) => `${row.provider}/${row.model}`)
  const modelTotals = [...models.entries()]
    .map(([key, group]) => {
      const first = group[0]
      return { key, provider: first.provider, model: first.model, ...total(group) }
    })
    .sort((a, b) => b.cost - a.cost || b.requests - a.requests)

  lines.push("### By model")
  lines.push("")
  if (modelTotals.length > 15) {
    lines.push(`_Showing the top 15 of ${modelTotals.length} models by cost._`)
    lines.push("")
  }
  lines.push("| Model | Provider | Requests | Tokens | Cost |")
  lines.push("| --- | --- | ---: | ---: | ---: |")
  for (const model of modelTotals.slice(0, 15)) {
    lines.push(
      `| ${model.model || "(unknown)"} | ${model.provider || "(unknown)"} | ${int(model.requests)} | ${tokens(model.tokens)} | ${usd(model.cost)} |`,
    )
  }
  lines.push("")

  const members = groupBy(rows, (row) => row.userID || row.userName || "unknown")
  if (members.size > 1) {
    const memberTotals = [...members.entries()]
      .map(([key, group]) => ({ key, name: group[0].userName || group[0].userID || "unknown", ...total(group) }))
      .sort((a, b) => b.cost - a.cost || b.requests - a.requests)
    lines.push("### By member")
    lines.push("")
    lines.push("| Member | Requests | Tokens | Cost |")
    lines.push("| --- | ---: | ---: | ---: |")
    for (const member of memberTotals.slice(0, 20)) {
      lines.push(`| ${member.name} | ${int(member.requests)} | ${tokens(member.tokens)} | ${usd(member.cost)} |`)
    }
    lines.push("")
  }

  lines.push(
    "_Free models, subscription usage, and service accounts are included. Web search and other hosted services are not._",
  )

  return lines.join("\n")
}

function total(rows: UsageRow[]): Totals {
  const totals: Totals = {
    requests: 0,
    input: 0,
    output: 0,
    cacheRead: 0,
    cacheWrite: 0,
    tokens: 0,
    cost: 0,
  }
  for (const row of rows) {
    totals.requests += row.requests
    totals.input += row.input
    totals.output += row.output
    totals.cacheRead += row.cacheRead
    totals.cacheWrite += row.cacheWrite
    totals.tokens += row.input + row.output + row.cacheRead + row.cacheWrite
    totals.cost += row.cost
  }
  return totals
}

function groupBy<T>(items: T[], key: (item: T) => string): Map<string, T[]> {
  const groups = new Map<string, T[]>()
  for (const item of items) {
    const value = key(item)
    const list = groups.get(value)
    if (list) list.push(item)
    else groups.set(value, [item])
  }
  return groups
}

function int(value: number): string {
  return new Intl.NumberFormat("en-US", { maximumFractionDigits: 0 }).format(value)
}

function tokens(value: number): string {
  if (value >= 1_000_000_000) return `${trim(value / 1_000_000_000)}B`
  if (value >= 1_000_000) return `${trim(value / 1_000_000)}M`
  if (value >= 1_000) return `${trim(value / 1_000)}k`
  return String(Math.round(value))
}

function usd(value: number): string {
  if (!Number.isFinite(value) || value === 0) return "$0.00"
  if (Math.abs(value) < 0.01) return `$${value.toFixed(4)}`
  if (Math.abs(value) < 1) return `$${value.toFixed(3)}`
  return `$${value.toFixed(2)}`
}

function trim(value: number): string {
  return value.toFixed(1).replace(/\.0$/, "")
}

function errorMarkdown(error: unknown): string {
  const message = error instanceof UsageError ? error.message : messageOf(error)
  return [
    `## OpenCode usage unavailable`,
    "",
    message,
    "",
    "The plugin reads the account you signed in to with `opencode auth login` → OpenCode. Workspace usage needs an owner or admin account.",
  ].join("\n")
}

function messageOf(error: unknown): string {
  if (error instanceof Error) {
    if (error.name === "AbortError") return "The request to OpenCode Console was cancelled."
    return error.message
  }
  return String(error)
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms))
}
