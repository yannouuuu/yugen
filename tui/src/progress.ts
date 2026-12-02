// Écran d'installation, inspiré de la mise à jour d'OpenCode dans le
// terminal : fenêtre centrée, étape en cours avec son journal, et une
// « rail » qui se remplit au fil des étapes.
//
// install.sh --worker écrit sur sa sortie standard une ligne par événement :
//   YUGEN<TAB><type><TAB><texte>
// avec <type> ∈ { plan, section, step, live, ok, warn, info, fail, log, end }.
// « plan » annonce les étapes (séparées par |), « live » est la dernière
// ligne du journal de l'étape en cours.

import { spawn, type ChildProcess } from "node:child_process"
import { createInterface } from "node:readline"
import { join } from "node:path"
import { StyledText, TextRenderable, bold, fg, t, type KeyEvent, type TextChunk } from "@opentui/core"
import type { Answers, Env } from "./env.ts"
import { type App, type Screen, type Text, chunksOf, gap, line, mix, right, row, styled, truncate, wrapText } from "./ui.ts"

const PREFIX = "YUGEN\t"
const FRAMES = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

export interface WorkerResult {
  code: number | null
  logDir: string
}

export class ProgressScreen implements Screen {
  readonly title = "yugen · 幽玄"
  step = ""
  private readonly app: App
  private readonly subtitle: string
  /** Étapes annoncées par l'installeur, dans l'ordre. */
  private stages: string[] = []
  private sections = 0
  private current = ""
  private currentDone = false
  private live = ""
  private readonly warnings: string[] = []
  private readonly notes: string[] = []
  private failure = ""
  logDir = ""
  /** Code de sortie du travailleur une fois terminé. */
  result: WorkerResult | null = null
  onClose: (() => void) | null = null
  private rail: TextChunk[] = []
  private spinner = ""
  private railText: TextRenderable | null = null
  private spinText: TextRenderable | null = null
  private titleText: TextRenderable | null = null
  private pos = 0
  private pulse = 0
  private spinFrame = 0
  private spinClock = 0
  private stopAnim: (() => void) | null = null

  constructor(app: App, opts: { env: Env; answers: Answers }) {
    this.app = app
    const { answers } = opts
    const theme = answers.theme === "omarchy" ? "thème Omarchy" : "thème autonome"
    const mode = answers.installMode === "user" ? "mode utilisateur" : "mode système"
    this.subtitle = `${mode} · ${theme} · ${answers.selected.length} paquet(s)`
  }

  hints(): string {
    if (this.result) return "entrée ou échap : quitter"
    return "ctrl+c : interrompre l'installation"
  }

  /** Applique une ligne du protocole (ou une ligne brute). */
  ingest(raw: string): void {
    if (!raw.trim()) return
    if (!raw.startsWith(PREFIX)) {
      this.notes.push(raw)
      return
    }
    const [type, ...rest] = raw.slice(PREFIX.length).split("\t")
    const text = rest.join(" ").trim()
    switch (type) {
      case "plan":
        this.stages = text.split("|").filter(Boolean)
        break
      case "section":
        if (this.sections >= this.stages.length) this.stages.push(text)
        this.sections++
        this.current = ""
        this.live = ""
        break
      case "step":
        this.current = text
        this.currentDone = false
        this.live = ""
        break
      case "live":
        this.live = text
        break
      case "ok":
        if (this.current) this.currentDone = true
        break
      case "warn":
        if (text) this.warnings.push(text)
        break
      case "info":
        if (text) this.notes.push(text)
        break
      case "fail":
        this.failure = text
        this.currentDone = true
        break
      case "log":
        this.logDir = text
        break
      default:
        break
    }
    this.app.refresh()
  }

  /** Étape courante (0 avant la première section). */
  get phase(): number {
    return Math.max(0, Math.min(this.sections, this.stages.length) - 1)
  }

  start(): void {
    this.stop()
    this.stopAnim = this.app.renderer.onAnimationTick(30, (dt) => this.tick(dt))
  }

  stop(): void {
    this.stopAnim?.()
    this.stopAnim = null
  }

  /** La préparation demande le terminal (mot de passe sudo). */
  prepare(): void {
    this.current = "Préparation de l'installation…"
    this.currentDone = false
    this.live = "Le mot de passe sudo peut être demandé dans le terminal."
    this.app.refresh()
  }

  /** Arrêt avant l'installation proprement dite. */
  abort(message: string): void {
    this.failure = message
    this.current = ""
    this.live = ""
  }

  finish(result: WorkerResult): void {
    this.result = result
    this.stop()
    // Une dernière frame peint la rail pleine (ou à son point d'arrêt).
    this.pos = result.code === 0 ? 1 : this.pos
    this.tick(0)
    this.app.refresh()
  }

  private tick(dt: number): void {
    const total = Math.max(1, this.stages.length)
    const target = this.result ? this.pos : (this.phase + 1) / total
    this.pos += (target - this.pos) * Math.min(1, (dt / 1000) * 5)
    this.pulse = (this.pulse + dt / 1100) % 1
    this.spinClock += dt
    if (this.spinClock >= 80) {
      this.spinClock = 0
      this.spinFrame = (this.spinFrame + 1) % FRAMES.length
    }
    this.paint()
  }

  /** Ligne d'état : spinner et étape en cours, ou bilan final. */
  private statusParts(): { spin: string; title: Text; extra: Text[] } {
    const p = this.app.pal
    const max = Math.max(8, this.app.innerWidth - 6)
    if (!this.result) {
      const title = this.current ? this.current.replace(/…$/, "") : (this.stages[this.phase] ?? "Préparation…")
      const shown = this.currentDone ? t`${fg(p.ok)("✓ ")}${fg(p.ok)(truncate(title, max))}` : fg(p.text)(bold(truncate(title, max)))
      const extra: Text[] = []
      if (this.live && !this.currentDone) extra.push(fg(p.dim)(truncate(this.live, max)))
      return { spin: this.spinner, title: shown, extra }
    }
    const extra: Text[] = []
    if (this.result.code === 0) {
      for (const l of wrapText("Lancez « doom doctor », puis « emacs ». Ouvrez un nouveau terminal pour que le PATH soit à jour.", max)) {
        extra.push(fg(p.dim)(l))
      }
      return { spin: "✔", title: bold(fg(p.ok)("yugen est prêt.")), extra }
    }
    if (this.failure) extra.push(fg(p.err)(truncate(this.failure, max)))
    return { spin: "✘", title: bold(fg(p.err)("L'installation s'est arrêtée.")), extra }
  }

  /** Avertissements pendant l'installation, détails et journal à la fin. */
  private detailLines(): Text[] {
    const p = this.app.pal
    const max = Math.max(8, this.app.innerWidth - 6)
    if (!this.result) {
      if (!this.warnings.length) return []
      return [fg(p.warn)(`● ${this.warnings.length} avertissement(s)`)]
    }
    const out: Text[] = []
    const lines: Text[] = []
    for (const w of this.warnings) {
      for (const l of wrapText(`● ${w}`, max)) lines.push(fg(p.warn)(l))
    }
    const room = Math.max(0, this.app.innerHeight - 8 - (this.result.code === 0 ? 2 : 1))
    out.push(...lines.slice(0, room))
    if (lines.length > room) out.push(fg(p.dim)(`… et ${lines.length - room} autre(s) ligne(s), voir le journal`))
    if ((this.warnings.length > 0 || this.result.code !== 0) && this.logDir) {
      out.push(fg(p.dim)(`journal : ${this.logDir}`))
    }
    return out
  }

  /** Noms des étapes ; celle en cours est mise en évidence. */
  private stagesLine(): StyledText {
    const p = this.app.pal
    const parts: TextChunk[] = []
    const done = this.result?.code === 0
    this.stages.forEach((name, i) => {
      if (i) parts.push(fg(p.dim)(" → "))
      if (done || i < this.phase) parts.push(fg(p.ok)(name))
      else if (i === this.phase && !this.result) parts.push(bold(fg(p.rose)(name)))
      else parts.push(fg(p.dim)(name))
    })
    return new StyledText(parts)
  }

  private paint(): void {
    const p = this.app.pal
    const width = Math.max(4, this.app.innerWidth - 10)
    const filled = Math.round(Math.max(0, Math.min(1, this.pos)) * width)
    const success = this.result?.code === 0
    const center = this.pulse * (filled + 12) - 6
    const chunks: TextChunk[] = []
    let run = ""
    let runColor = ""
    const push = (ch: string, color: string): void => {
      if (run && color !== runColor) {
        chunks.push(fg(runColor)(run))
        run = ""
      }
      run += ch
      runColor = color
    }
    for (let i = 0; i < width; i++) {
      if (i < filled) {
        const glow = Math.max(0, 1 - Math.abs(i - center) / 6) ** 2
        push("━", success ? mix(p.rose, p.ok, 0.85) : mix(p.rose, p.roseLight, glow))
      } else {
        push("·", success ? p.dim : p.border)
      }
    }
    if (run) chunks.push(fg(runColor)(run))
    this.rail = chunks
    this.spinner = FRAMES[this.spinFrame]
    if (this.railText) this.railText.content = new StyledText(this.rail)
    if (this.spinText && !this.result) this.spinText.content = new StyledText([fg(p.rose)(this.spinner)])
  }

  mount(): void {
    const app = this.app
    const ctx = app.renderer
    const p = app.pal
    this.step = ""

    app.content.add(line(ctx, bold("Installation de yugen"), { indent: 2, color: p.text }))
    app.content.add(line(ctx, this.subtitle, { indent: 2, color: p.dim }))
    app.content.add(gap(ctx))

    const status = this.statusParts()
    if (!this.result) {
      this.spinText = new TextRenderable(ctx, { id: "spin" })
      this.titleText = new TextRenderable(ctx, { id: "step-title", content: styled(status.title) })
      app.content.add(row(ctx, [this.spinText, " ", this.titleText], { indent: 2 }))
    } else {
      this.spinText = null
      const head = fg(this.result.code === 0 ? p.ok : p.err)(status.spin)
      app.content.add(line(ctx, new StyledText([head, ...chunksOf(fg(p.text)(" ")), ...chunksOf(status.title)]), { indent: 2 }))
    }
    for (const l of status.extra) app.content.add(line(ctx, l, { indent: 4 }))
    app.content.add(gap(ctx))

    this.railText = new TextRenderable(ctx, { id: "rail", content: new StyledText(this.rail), flexShrink: 0 })
    const counter = `${this.result ? this.stages.length : this.phase + 1}/${Math.max(1, this.stages.length)}`
    app.content.add(row(ctx, [this.railText, right(ctx, fg(p.dim)(counter))], { indent: 2 }))
    if (this.stages.length) app.content.add(line(ctx, this.stagesLine(), { indent: 2 }))
    app.content.add(gap(ctx))

    for (const l of this.detailLines()) app.content.add(line(ctx, l, { indent: 2 }))
    // Peint une première fois la rail et le spinner ; les frames suivantes
    // viennent de l'horloge d'animation, qui amène la rail à son nouveau niveau.
    this.paint()
  }

  /** Avance l'animation de DT millisecondes (utilisé par les tests). */
  tickNow(dt: number): void {
    this.tick(dt)
  }

  onKey(key: KeyEvent): void {
    if (!this.result) return
    if (key.name === "return" || key.name === "escape" || key.name === "q" || key.name === "Q") this.onClose?.()
  }
}

/** Travailleur en cours, pour que Ctrl+C lui soit transmis. */
let currentWorker: ChildProcess | null = null

export function interruptWorker(): boolean {
  if (!currentWorker) return false
  currentWorker.kill("SIGINT")
  return true
}

/** Lance l'installation en deux temps.
 *  1. Préparation, terminal rendu : sudo y demande son mot de passe.
 *  2. `install.sh --worker`, interface visible : plus aucune question.
 *  `onClose` est appelé quand l'utilisateur quitte l'écran de bilan. */
export async function runInstall(
  app: App,
  opts: { repo: string; answersPath: string; env: Env; answers: Answers; onClose?: () => void },
): Promise<WorkerResult> {
  const screen = new ProgressScreen(app, { env: opts.env, answers: opts.answers })
  screen.onClose = opts.onClose ?? null
  app.setScreen(screen)
  screen.start()

  const env = {
    ...process.env,
    YUGEN_ANSWERS: opts.answersPath,
    YUGEN_NO_DOWNLOAD: opts.env.noDownload ? "1" : "0",
    YUGEN_SKIP_SYNC: opts.env.skipSync ? "1" : "0",
  }
  const script = join(opts.repo, "install.sh")

  // 1. Préparation : le terminal est rendu à sudo le temps du mot de passe.
  screen.prepare()
  await app.renderer.suspend()
  let prepared: number | null = null
  try {
    const prep = spawn("bash", [script, "--worker"], { cwd: opts.repo, stdio: "inherit", env: { ...env, YUGEN_PREPARE: "1" } })
    currentWorker = prep
    prepared = await new Promise<number | null>((resolve) => {
      prep.on("close", (c) => resolve(c))
      prep.on("error", () => resolve(null))
    })
  } finally {
    currentWorker = null
    await app.renderer.resume()
  }
  if (prepared !== 0) {
    const failed: WorkerResult = { code: prepared ?? 2, logDir: "" }
    screen.abort(prepared === null ? "L'installeur n'a pas pu être lancé." : "Préparation interrompue (mot de passe sudo refusé ?).")
    screen.finish(failed)
    return failed
  }

  // 2. Installation, interface visible.
  let code: number | null = null
  try {
    const child = spawn("bash", [script, "--worker"], { cwd: opts.repo, stdio: ["ignore", "pipe", "pipe"], env })
    currentWorker = child
    const out = createInterface({ input: child.stdout })
    out.on("line", (l) => screen.ingest(l))
    let errBuf = ""
    child.stderr.on("data", (chunk: Buffer) => {
      errBuf += chunk.toString()
      let idx = errBuf.indexOf("\n")
      while (idx >= 0) {
        screen.ingest(errBuf.slice(0, idx))
        errBuf = errBuf.slice(idx + 1)
        idx = errBuf.indexOf("\n")
      }
    })
    code = await new Promise<number | null>((resolve) => {
      child.on("close", (c) => {
        if (errBuf.trim()) screen.ingest(errBuf)
        resolve(c)
      })
      child.on("error", () => resolve(null))
    })
  } finally {
    currentWorker = null
  }

  const result: WorkerResult = { code, logDir: screen.logDir }
  screen.finish(result)
  return result
}
