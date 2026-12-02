// Socle commun de l'interface : palette, fenêtre centrée (en-tête, contenu,
// rappel des touches), mesure de largeur et petites briques de mise en page.

import {
  BoxRenderable,
  CliRenderEvents,
  TextRenderable,
  bold,
  fg,
  isStyledText,
  t,
  type CliRenderer,
  type KeyEvent,
  type StyledText,
  type TextChunk,
} from "@opentui/core"

export { BoxRenderable, TextRenderable, bold, bg, dim, fg, italic, t } from "@opentui/core"

export interface Palette {
  /** Fond de la fenêtre. */
  bg: string
  text: string
  dim: string
  rose: string
  /** Rose clair, pour les dégradés et les surbrillances. */
  roseLight: string
  ok: string
  warn: string
  err: string
  /** Fond de la ligne sous le curseur. */
  sel: string
  /** Fond des panneaux d'aide. */
  bar: string
  border: string
}

// Une seule palette, sombre et autonome : la fenêtre garde le même aspect
// quel que soit le thème du terminal, qui reste visible autour.
export const PAL: Palette = {
  bg: "#1b1719",
  text: "#ece6e7",
  dim: "#8e8389",
  rose: "#d58c98",
  roseLight: "#f0c4cb",
  ok: "#8fcb8f",
  warn: "#e0b36a",
  err: "#e47575",
  sel: "#2e2227",
  bar: "#251f22",
  border: "#6a555c",
}

export interface Screen {
  /** Titre affiché dans l'en-tête de la fenêtre. */
  title: string
  /** Repère à droite de l'en-tête (« 2/5 »). */
  step?: string
  /** Rappel des touches, affiché en bas de la fenêtre. */
  hints(): string
  /** Reconstruit le contenu de l'écran. */
  mount(): void
  onKey(key: KeyEvent): void
}

// ── Largeur affichée ────────────────────────────────────────────────

function isWide(cp: number): boolean {
  return (
    (cp >= 0x1100 && cp <= 0x115f) ||
    (cp >= 0x2e80 && cp <= 0xa4cf && cp !== 0x303f) ||
    (cp >= 0xac00 && cp <= 0xd7a3) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xfe30 && cp <= 0xfe6f) ||
    (cp >= 0xff00 && cp <= 0xff60) ||
    (cp >= 0xffe0 && cp <= 0xffe6) ||
    (cp >= 0x1f300 && cp <= 0x1f64f) ||
    (cp >= 0x1f900 && cp <= 0x1f9ff) ||
    (cp >= 0x20000 && cp <= 0x3fffd)
  )
}

function charWidth(ch: string): number {
  const cp = ch.codePointAt(0) as number
  if (cp >= 0x0300 && cp <= 0x036f) return 0
  if (cp === 0x200b || cp === 0xfe0f) return 0
  return isWide(cp) ? 2 : 1
}

export function strWidth(s: string): number {
  let w = 0
  for (const ch of s) w += charWidth(ch)
  return w
}

/** Coupe S pour qu'elle tienne dans MAX colonnes. */
export function truncate(s: string, max: number): string {
  if (max <= 0) return ""
  let w = 0
  let out = ""
  for (const ch of s) {
    const cw = charWidth(ch)
    if (w + cw > max) break
    out += ch
    w += cw
  }
  return out
}

export function padEnd(s: string, n: number): string {
  const w = strWidth(s)
  return w >= n ? s : s + " ".repeat(n - w)
}

/** Mélange deux couleurs hexadécimaires (T = 0 : A, T = 1 : B). */
export function mix(a: string, b: string, k: number): string {
  const pa = parseInt(a.slice(1), 16)
  const pb = parseInt(b.slice(1), 16)
  const f = Math.max(0, Math.min(1, k))
  const ch = (shift: number): string => {
    const va = (pa >> shift) & 0xff
    const vb = (pb >> shift) & 0xff
    return Math.round(va + (vb - va) * f).toString(16).padStart(2, "0")
  }
  return `#${ch(16)}${ch(8)}${ch(0)}`
}

// ── Briques ─────────────────────────────────────────────────────────

/** Contenu textuel : texte brut, stylisé, ou fragment stylisé. */
export type Text = string | StyledText | TextChunk
/** Segment d'une ligne : contenu ou renderable déjà construit. */
export type Part = Text | TextRenderable

/** Normalise un contenu textuel en StyledText. */
export function styled(part: Text): StyledText {
  if (isStyledText(part)) return part
  return t`${part}`
}

/** Fragments stylisés d'un contenu textuel. */
export function chunksOf(part: Text): TextChunk[] {
  if (isStyledText(part)) return part.chunks
  if (typeof part === "string") return t`${part}`.chunks
  return [part]
}

export interface RowOptions {
  /** Fond de toute la ligne. */
  bg?: string
  /** Marge gauche, en colonnes. */
  indent?: number
  /** Couleur par défaut des segments sans couleur explicite. */
  color?: string
}

/** Une ligne pleine largeur : plusieurs segments posés côte à côte. */
export function row(ctx: CliRenderer, parts: Part[], opts: RowOptions = {}): BoxRenderable {
  const box = new BoxRenderable(ctx, {
    flexDirection: "row",
    width: "100%",
    height: 1,
    flexShrink: 0,
    backgroundColor: opts.bg,
    alignItems: "center",
  })
  if (opts.indent) {
    box.add(new TextRenderable(ctx, { content: " ".repeat(opts.indent), fg: opts.color }))
  }
  for (const part of parts) {
    if (part instanceof TextRenderable) box.add(part)
    else box.add(new TextRenderable(ctx, { content: styled(part), fg: opts.color }))
  }
  return box
}

/** Segment qui occupe l'espace restant, texte aligné à droite. */
export function right(ctx: CliRenderer, text: Text): TextRenderable {
  return new TextRenderable(ctx, { content: styled(text), flexGrow: 1, flexShrink: 1, textAlign: "right" })
}

/** Texte simple sur une ligne. */
export function line(ctx: CliRenderer, text: Text, opts: RowOptions = {}): BoxRenderable {
  return row(ctx, [text], opts)
}

/** Ligne centrée dans la largeur du contenu. */
export function center(ctx: CliRenderer, text: Text, width: number, color?: string): BoxRenderable {
  const box = new BoxRenderable(ctx, {
    flexDirection: "row",
    width: "100%",
    height: 1,
    flexShrink: 0,
    justifyContent: "center",
    alignItems: "center",
  })
  box.add(new TextRenderable(ctx, { content: styled(text), fg: color }))
  void width
  return box
}

/** Espace vertical. */
export function gap(ctx: CliRenderer, height = 1): BoxRenderable {
  return new BoxRenderable(ctx, { width: "100%", height, flexShrink: 0 })
}

/** Paragraphe replié sur la largeur donnée. */
export function wrapText(text: string, width: number): string[] {
  const out: string[] = []
  let cur = ""
  let curW = 0
  for (const word of text.split(/\s+/)) {
    const ww = strWidth(word)
    if (cur && curW + 1 + ww > width) {
      out.push(cur)
      cur = ""
      curW = 0
    }
    if (!cur) {
      cur = word
      curW = ww
    } else {
      cur += " " + word
      curW += 1 + ww
    }
  }
  if (cur) out.push(cur)
  return out
}

// ── Fenêtre centrée ─────────────────────────────────────────────────

export class App {
  readonly renderer: CliRenderer
  readonly pal: Palette = PAL
  width: number
  height: number
  frameWidth: number
  frameHeight: number
  private readonly stage: BoxRenderable
  readonly frame: BoxRenderable
  private readonly headerTitle: TextRenderable
  private readonly headerStep: TextRenderable
  readonly content: BoxRenderable
  private readonly hintText: TextRenderable
  private screen: Screen | null = null

  private readonly keyHandler = (key: KeyEvent): void => {
    this.screen?.onKey(key)
  }

  private readonly resizeHandler = (): void => {
    this.width = this.renderer.width
    this.height = this.renderer.height
    this.layout()
    this.refresh()
  }

  constructor(renderer: CliRenderer) {
    this.renderer = renderer
    this.width = renderer.width
    this.height = renderer.height
    this.frameWidth = 0
    this.frameHeight = 0
    const p = this.pal

    this.stage = new BoxRenderable(renderer, { id: "stage", position: "relative", flexShrink: 0 })
    this.frame = new BoxRenderable(renderer, {
      id: "frame",
      position: "absolute",
      borderStyle: "rounded",
      borderColor: p.border,
      backgroundColor: p.bg,
      flexDirection: "column",
      padding: 1,
      flexShrink: 0,
    })
    const header = new BoxRenderable(renderer, {
      id: "header",
      flexDirection: "row",
      width: "100%",
      height: 1,
      flexShrink: 0,
      paddingLeft: 1,
      paddingRight: 1,
      alignItems: "center",
    })
    this.headerTitle = new TextRenderable(renderer, { id: "header-title", flexGrow: 1, flexShrink: 1 })
    this.headerStep = new TextRenderable(renderer, { id: "header-step", flexShrink: 0 })
    header.add(this.headerTitle)
    header.add(this.headerStep)

    this.content = new BoxRenderable(renderer, {
      id: "content",
      width: "100%",
      flexGrow: 1,
      flexShrink: 1,
      flexDirection: "column",
      justifyContent: "center",
      overflow: "hidden",
      paddingLeft: 1,
      paddingRight: 1,
    })

    const footer = new BoxRenderable(renderer, {
      id: "footer",
      flexDirection: "row",
      width: "100%",
      height: 1,
      flexShrink: 0,
      justifyContent: "center",
      alignItems: "center",
    })
    this.hintText = new TextRenderable(renderer, { id: "footer-text" })
    footer.add(this.hintText)

    this.frame.add(header)
    this.frame.add(this.content)
    this.frame.add(footer)
    this.stage.add(this.frame)
    renderer.root.add(this.stage)

    renderer.keyInput.on("keypress", this.keyHandler)
    renderer.on(CliRenderEvents.RESIZE, this.resizeHandler)
    renderer.once("destroy", () => {
      renderer.keyInput.off("keypress", this.keyHandler)
      renderer.off(CliRenderEvents.RESIZE, this.resizeHandler)
    })
    this.layout()
  }

  /** Largeur utile à l'intérieur du contenu. */
  get innerWidth(): number {
    return Math.max(10, this.frameWidth - 6)
  }

  /** Hauteur utile à l'intérieur du contenu (hors bordure, marges, en-tête et rappel). */
  get innerHeight(): number {
    return Math.max(2, this.frameHeight - 6)
  }

  get tooSmall(): boolean {
    return this.width < 50 || this.height < 14
  }

  /** Dimensionne et centre la fenêtre dans le terminal. */
  private layout(): void {
    this.stage.width = this.width
    this.stage.height = this.height
    this.frameWidth = Math.max(30, Math.min(82, this.width - 2))
    this.frameHeight = Math.max(6, Math.min(26, this.height - 2))
    this.frame.width = this.frameWidth
    this.frame.height = this.frameHeight
    this.frame.left = Math.floor((this.width - this.frameWidth) / 2)
    this.frame.top = Math.floor((this.height - this.frameHeight) / 2)
  }

  setScreen(screen: Screen): void {
    this.screen = screen
    this.refresh()
  }

  /** Met à jour en-tête et rappel des touches, puis le contenu. */
  refresh(): void {
    const p = this.pal
    const title = this.screen?.title ?? "yugen · 幽玄"
    this.headerTitle.content = t`${bold(fg(p.rose)(title))}`
    this.headerStep.content = this.screen?.step ? t`${fg(p.dim)(this.screen.step)}` : t``
    const hints = this.screen?.hints() ?? ""
    this.hintText.content = t`${fg(p.dim)(truncate(hints, this.innerWidth))}`
    this.mount()
  }

  /** Reconstruit le contenu de l'écran courant. */
  mount(): void {
    this.clear()
    if (this.tooSmall) {
      this.content.add(line(this.renderer, t`${fg(this.pal.warn)("Terminal trop petit : 50 colonnes × 14 lignes au minimum.")}`))
      return
    }
    this.screen?.mount()
  }

  /** Efface le contenu avant de le reconstruire. */
  clear(): void {
    for (const child of this.content.getChildren()) this.content.remove(child)
  }
}
