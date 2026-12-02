// Écrans de l'assistant : environnement, mode, thème, paquets, récapitulatif.

import type { KeyEvent, StyledText, TextChunk } from "@opentui/core"
import type { Answers, Env, Item } from "./env.ts"
import { GROUP_LABELS, GROUP_ORDER } from "./env.ts"
import {
  type App,
  type Screen,
  type Text,
  BoxRenderable,
  TextRenderable,
  bold,
  fg,
  gap,
  line,
  right,
  row,
  t,
  truncate,
  wrapText,
} from "./ui.ts"

/** Contrôle exercé par les écrans sur le déroulé de l'assistant. */
export interface Wizard {
  /** Va à l'étape N (0 à 4) ; négatif pour annuler. */
  go(step: number): void
  /** Termine l'assistant avec les réponses courantes. */
  finish(): void
}

const STEPS = 5
const INDENT = 2
const TAG_WIDTH = 16

// ── Aides ───────────────────────────────────────────────────────────

function isUp(key: KeyEvent): boolean {
  return key.name === "up" || (key.name === "k" && !key.ctrl && !key.meta)
}

function isDown(key: KeyEvent): boolean {
  return key.name === "down" || (key.name === "j" && !key.ctrl && !key.meta)
}

function isQuit(key: KeyEvent): boolean {
  return key.name === "escape" || ((key.name === "q" || key.name === "Q") && !key.ctrl)
}

function hints(...pairs: [string, string][]): string {
  return pairs.map(([k, v]) => `${k} ${v}`).join(" · ")
}

/** Paragraphe replié sur la largeur disponible, à l'indentation donnée. */
function paragraph(app: App, text: string, indent: number, color?: string): number {
  const lines = wrapText(text, app.innerWidth - indent - 1)
  for (const l of lines) app.content.add(line(app.renderer, color ? t`${fg(color)(l)}` : l, { indent, color }))
  return lines.length
}

/** Panneau d'aide : texte replié sur un fond légèrement marqué. */
function helpPanel(app: App, text: string, height: number): void {
  const box = new BoxRenderable(app.renderer, {
    width: "100%",
    height,
    flexShrink: 0,
    flexDirection: "column",
    backgroundColor: app.pal.bar,
    paddingLeft: 1,
    paddingRight: 1,
  })
  const lines = wrapText(text, app.innerWidth - 2)
  for (const l of lines.slice(0, height)) {
    box.add(new TextRenderable(app.renderer, { content: l, fg: app.pal.dim }))
  }
  app.content.add(box)
}

const HELP_HEIGHT = 3

/** Ligne « libellé : valeur » alignée. */
function factRow(app: App, label: string, value: Text): void {
  app.content.add(
    row(app.renderer, [t`${fg(app.pal.dim)(label.padEnd(14))}`, value], { indent: INDENT, color: app.pal.text }),
  )
}

/** Ligne de liste : marqueur (3 colonnes), libellé, étiquette alignée à droite. */
function listRow(app: App, marker: string | TextChunk | StyledText, label: string, tag: Text, cursor: boolean, labelColor?: string): void {
  const labelMax = Math.max(8, app.innerWidth - 1 - 3 - 1 - TAG_WIDTH - 2)
  const raw = truncate(label, labelMax)
  const styled: string | TextChunk = cursor ? bold(raw) : raw
  const colored = labelColor ? fg(labelColor)(styled) : styled
  app.content.add(
    row(app.renderer, [marker, " ", colored, right(app.renderer, tag)], {
      bg: cursor ? app.pal.sel : undefined,
      indent: 1,
      color: app.pal.text,
    }),
  )
}

function tag(text: string, color: string): Text {
  return t`${fg(color)(truncate(text, TAG_WIDTH))}`
}

// ── 1. Environnement ────────────────────────────────────────────────

class WelcomeScreen implements Screen {
  readonly title = "yugen · 幽玄"
  readonly step = `1/${STEPS}`
  private readonly app: App
  private readonly env: Env
  private readonly wiz: Wizard

  constructor(app: App, env: Env, wiz: Wizard) {
    this.app = app
    this.env = env
    this.wiz = wiz
  }

  hints(): string {
    return hints(["entrée", "commencer"], ["échap", "quitter"])
  }

  mount(): void {
    const app = this.app
    const p = app.pal
    // Blocs dans l'ordre visuel, du moins au plus indispensable. Quand le
    // terminal est court, on retire d'abord les explications, puis les
    // remarques, puis le titre : l'environnement et la consigne restent.
    const factRows: BoxRenderable[] = []
    const fact = (label: string, value: Text): void => {
      factRows.push(row(app.renderer, [fg(p.dim)(label.padEnd(14)), value], { indent: INDENT, color: p.text }))
    }
    fact("Distribution", truncate(this.env.distro, app.innerWidth - 18))
    fact("sudo", this.env.sudo ? fg(p.ok)("disponible") : fg(p.warn)("indisponible"))
    const emacs = this.env.emacs
    fact(
      "Emacs",
      emacs
        ? this.env.emacsOk
          ? t`${emacs} ${fg(p.ok)("✓")}`
          : t`${emacs} ${fg(p.warn)("trop ancien — 29.1 requis")}`
        : fg(p.warn)("absent"),
    )
    fact("Omarchy", this.env.omarchy ? fg(p.ok)("détecté") : "non détecté")
    if (this.env.aurHelper) fact("AUR", this.env.aurHelper)
    if (this.env.noDownload) fact("Réseau", fg(p.warn)("téléchargements désactivés"))

    const intro =
      "L'assistant demande comment installer, quel thème appliquer, puis quels paquets ajouter. " +
      "Rien n'est supprimé : une configuration existante est déplacée vers une sauvegarde horodatée."
    const blocks: { rows: BoxRenderable[]; essential: boolean }[] = [
      { rows: [line(app.renderer, bold("Configuration Doom Emacs — sobre, subtile, distribuable."), { indent: 1 }), gap(app.renderer)], essential: false },
      { rows: [line(app.renderer, fg(p.rose)(bold("Environnement détecté")), { indent: 1 }), gap(app.renderer)], essential: false },
      { rows: factRows, essential: true },
      { rows: [gap(app.renderer), ...wrapText(intro, app.innerWidth - 2).map((l) => line(app.renderer, l, { indent: 1, color: p.dim }))], essential: false },
      {
        rows: [gap(app.renderer), ...this.env.notes.map((note) => line(app.renderer, fg(p.warn)(`● ${truncate(note, app.innerWidth - 4)}`), { indent: 1 }))],
        essential: false,
      },
      { rows: [gap(app.renderer), line(app.renderer, t`${fg(p.rose)(bold("Entrée"))}${fg(p.text)(" pour commencer")}`, { indent: 1 })], essential: true },
    ]
    const height = (b: { rows: BoxRenderable[] }): number => b.rows.length
    let total = blocks.reduce((n, b) => n + height(b), 0)
    for (const b of [...blocks].reverse()) {
      if (total <= app.innerHeight) break
      if (b.essential || height(b) === 0) continue
      total -= height(b)
      b.rows = []
    }
    for (const b of blocks) for (const r of b.rows) app.content.add(r)
  }

  onKey(key: KeyEvent): void {
    if (key.name === "return" || key.name === "space") this.wiz.go(1)
    else if (isQuit(key)) this.wiz.go(-1)
  }
}

// ── 2 & 3. Choix unique ─────────────────────────────────────────────

interface Choice {
  value: string
  label: string
  detail: string
  /** Raison pour laquelle le choix est indisponible. */
  disabled?: string
}

class ChoiceScreen implements Screen {
  cursor = 0
  private readonly app: App
  private readonly wiz: Wizard
  private readonly heading: string
  private readonly stepNo: number
  private readonly intro: string
  private readonly choices: Choice[]
  private readonly current: string
  private readonly pick: (value: string) => void
  /** Écran affiché par Échap. */
  private readonly back: number

  constructor(
    app: App,
    wiz: Wizard,
    heading: string,
    stepNo: number,
    intro: string,
    choices: Choice[],
    current: string,
    pick: (value: string) => void,
    back: number,
  ) {
    this.back = back
    this.app = app
    this.wiz = wiz
    this.heading = heading
    this.stepNo = stepNo
    this.intro = intro
    this.choices = choices
    this.current = current
    this.pick = pick
    this.cursor = Math.max(0, choices.findIndex((c) => c.value === current))
  }

  get title(): string {
    return this.heading
  }

  get step(): string {
    return `${this.stepNo + 1}/${STEPS}`
  }

  hints(): string {
    return hints(["↑/↓", "choisir"], ["entrée", "valider"], ["échap", "retour"])
  }

  private enabled(): number[] {
    return this.choices.map((c, i) => (c.disabled ? -1 : i)).filter((i) => i >= 0)
  }

  mount(): void {
    const app = this.app
    const p = app.pal
    paragraph(app, this.intro, 1, p.dim)
    app.content.add(gap(app.renderer))
    this.choices.forEach((choice, i) => {
      const cursor = i === this.cursor
      const selected = choice.value === this.current
      const mark: string | TextChunk = cursor ? fg(p.rose)("❯ ") : "  "
      const dot = selected ? t`${mark}${fg(p.rose)("●")}` : t`${mark}${fg(p.dim)("○")}`
      const state = choice.disabled ? "indisponible" : selected ? "choisi" : ""
      listRow(app, dot, choice.label, tag(state, choice.disabled ? p.warn : p.rose), cursor, choice.disabled ? p.dim : undefined)
      if (choice.disabled) paragraph(app, choice.disabled, INDENT + 2, p.dim)
    })
    app.content.add(gap(app.renderer))
    const detail = this.choices[this.cursor]?.detail ?? ""
    helpPanel(app, detail, HELP_HEIGHT + 1)
  }

  onKey(key: KeyEvent): void {
    const enabled = this.enabled()
    if (!enabled.length) return
    if (isUp(key) || isDown(key)) {
      const pos = enabled.indexOf(this.cursor)
      const base = pos >= 0 ? pos : 0
      const next = enabled[(base + (isDown(key) ? 1 : -1) + enabled.length) % enabled.length]
      this.cursor = next
      this.app.refresh()
    } else if (key.name === "return" || key.name === "space") {
      const choice = this.choices[this.cursor]
      if (!choice || choice.disabled) return
      this.pick(choice.value)
      this.wiz.go(this.stepNo + 1)
    } else if (isQuit(key)) {
      this.wiz.go(this.back)
    }
  }
}

// ── 4. Paquets ──────────────────────────────────────────────────────

type PkgLine =
  | { kind: "gap" }
  | { kind: "group"; group: string }
  | { kind: "item"; item: Item; index: number }

class PackagesScreen implements Screen {
  readonly title = "Paquets à installer"
  readonly step = `4/${STEPS}`
  /** Indice dans la liste des éléments (pas des lignes). */
  cursor = 0
  private readonly app: App
  private readonly wiz: Wizard
  private readonly env: Env
  private readonly selected: Set<string>
  private readonly mode: () => Answers["installMode"]

  constructor(app: App, wiz: Wizard, env: Env, selected: Set<string>, mode: () => Answers["installMode"]) {
    this.app = app
    this.wiz = wiz
    this.env = env
    this.selected = selected
    this.mode = mode
  }

  hints(): string {
    return hints(["↑/↓", "naviguer"], ["espace", "cocher"], ["entrée", "valider"], ["échap", "retour"])
  }

  private items(): Item[] {
    const out: Item[] = []
    for (const g of GROUP_ORDER) out.push(...this.env.items.filter((i) => i.group === g))
    for (const i of this.env.items) if (!out.includes(i)) out.push(i)
    return out
  }

  private locked(item: Item): boolean {
    if (item.required) return true
    return this.mode() === "user" ? !item.user : !item.system
  }

  private status(item: Item): { text: string; color: string } {
    const p = this.app.pal
    if (item.installed) return { text: "installé", color: p.ok }
    if (item.required) return { text: "à installer", color: p.rose }
    if (this.locked(item)) return { text: this.mode() === "user" ? "root requis" : "indisponible", color: p.warn }
    return { text: "à installer", color: p.rose }
  }

  private lines(): PkgLine[] {
    const lines: PkgLine[] = []
    const items = this.items()
    for (const g of GROUP_ORDER) {
      const inGroup = items.filter((i) => i.group === g)
      if (!inGroup.length) continue
      if (lines.length) lines.push({ kind: "gap" })
      lines.push({ kind: "group", group: g })
      for (const item of inGroup) lines.push({ kind: "item", item, index: items.indexOf(item) })
    }
    return lines
  }

  mount(): void {
    const app = this.app
    const p = app.pal
    app.content.add(
      line(app.renderer, fg(p.dim)("Cochez ce que vous voulez installer (a : tout, n : aucun)."), { indent: 1 }),
    )
    app.content.add(gap(app.renderer))
    const lines = this.lines()
    // Une ligne d'introduction, deux espaces, le panneau d'aide, et jusqu'à
    // deux indicateurs de défilement quand la liste dépasse.
    const full = Math.max(3, app.innerHeight - HELP_HEIGHT - 3)
    const available = lines.length > full ? full - 2 : full
    const cursorLine = lines.findIndex((l) => l.kind === "item" && l.index === this.cursor)
    let start = 0
    if (lines.length > available) {
      start = Math.max(0, Math.min(cursorLine - Math.floor(available / 2), lines.length - available))
      while (start > 0 && lines[start].kind !== "item") start++
    }
    const shown = lines.slice(start, start + available)
    if (start > 0) {
      app.content.add(line(app.renderer, fg(p.dim)(`↑ ${start} ligne(s) plus haut`), { indent: 2 }))
    }
    for (const l of shown) {
      if (l.kind === "gap") {
        app.content.add(gap(app.renderer))
      } else if (l.kind === "group") {
        app.content.add(line(app.renderer, t`${fg(p.rose)(bold(GROUP_LABELS[l.group] ?? l.group))}`, { indent: 1 }))
      } else {
        const item = l.item
        const cursor = l.index === this.cursor
        const locked = this.locked(item)
        // Décoché seulement ce qui reste à installer et n'est pas installable
        // dans ce mode ; un élément déjà présent ou requis reste coché.
        const on = item.required || item.installed || (this.selected.has(item.id) && !locked)
        const st = this.status(item)
        const mark: string | TextChunk = cursor ? fg(p.rose)("❯ ") : "  "
        const box = on ? `[x]` : `[ ]`
        const marker = t`${mark}${fg(locked && !item.required ? p.dim : p.rose)(box)}`
        listRow(app, marker, item.label, tag(st.text, st.color), cursor)
      }
    }
    if (start + shown.length < lines.length) {
      app.content.add(line(app.renderer, fg(p.dim)(`↓ ${lines.length - start - shown.length} ligne(s) plus bas`), { indent: 2 }))
    }
    app.content.add(gap(app.renderer))
    const current = this.items()[this.cursor]
    const state = current ? this.status(current).text : ""
    helpPanel(app, current ? `${current.label} — ${state}. ${current.detail}` : "", HELP_HEIGHT)
  }

  onKey(key: KeyEvent): void {
    const items = this.items()
    if (!items.length) return
    if (isUp(key) || isDown(key)) {
      this.cursor = (this.cursor + (isDown(key) ? 1 : -1) + items.length) % items.length
      this.app.refresh()
    } else if (key.name === "space") {
      const item = items[this.cursor]
      if (!this.locked(item)) {
        if (this.selected.has(item.id)) this.selected.delete(item.id)
        else this.selected.add(item.id)
        this.app.refresh()
      }
    } else if (key.name === "a" || key.name === "A") {
      for (const item of items) if (!this.locked(item)) this.selected.add(item.id)
      this.app.refresh()
    } else if (key.name === "n" || key.name === "N") {
      for (const item of items) if (!this.locked(item)) this.selected.delete(item.id)
      this.app.refresh()
    } else if (key.name === "return") {
      this.wiz.go(4)
    } else if (isQuit(key)) {
      this.wiz.go(2)
    }
  }
}

// ── 5. Récapitulatif ────────────────────────────────────────────────

class SummaryScreen implements Screen {
  readonly title = "Récapitulatif"
  readonly step = `5/${STEPS}`
  private readonly app: App
  private readonly wiz: Wizard
  private readonly env: Env
  private readonly answers: () => Answers

  constructor(app: App, wiz: Wizard, env: Env, answers: () => Answers) {
    this.app = app
    this.wiz = wiz
    this.env = env
    this.answers = answers
  }

  hints(): string {
    return hints(["entrée", "installer"], ["échap", "modifier"])
  }

  mount(): void {
    const app = this.app
    const p = app.pal
    const a = this.answers()
    app.content.add(line(app.renderer, t`${fg(p.dim)("Vérifiez vos choix avant de lancer l'installation.")}`, { indent: 1 }))
    app.content.add(gap(app.renderer))
    factRow(
      app,
      "Mode",
      a.installMode === "user"
        ? t`${bold("Utilisateur")}${fg(p.dim)(" — dossier personnel, aucun sudo")}`
        : t`${bold("Système")}${fg(p.dim)(` — paquets via ${this.env.pkgManager}`)}`,
    )
    factRow(
      app,
      "Thème",
      a.theme === "omarchy"
        ? t`${bold("Intégration Omarchy")}${fg(p.dim)(" — suit le thème Omarchy")}`
        : t`${bold("Autonome yugen")}${fg(p.dim)(" — clair, filtre rosé")}`,
    )
    const chosen = this.env.items.filter((i) => a.selected.includes(i.id))
    const toInstall = chosen.filter((i) => !i.installed)
    factRow(
      app,
      "Paquets",
      t`${bold(String(chosen.length))}${fg(p.dim)(` sélectionné(s), ${toInstall.length} à installer`)}`,
    )
    paragraph(
      app,
      `À installer : ${toInstall.map((i) => i.label).join(", ") || "rien, tout est déjà présent"}.`,
      INDENT + 2,
      p.dim,
    )
    const skipped = this.env.items.filter((i) => !i.required && !i.installed && !a.selected.includes(i.id))
    if (skipped.length) {
      app.content.add(gap(app.renderer))
      paragraph(
        app,
        `Ignorés : ${skipped.map((i) => i.label).join(", ")}. L'éditeur reste complet ; ces langages n'auront pas de completion avancée.`,
        INDENT + 2,
        p.warn,
      )
    }
    const admin = chosen.filter((i) => !i.installed && (a.installMode === "user" ? !i.user : !i.system))
    if (admin.length) {
      app.content.add(gap(app.renderer))
      paragraph(app, `À demander à votre administrateur : ${admin.map((i) => i.label).join(", ")}.`, INDENT + 2, p.warn)
    }
    if (this.env.noDownload) {
      app.content.add(gap(app.renderer))
      paragraph(
        app,
        "Téléchargements désactivés (--no-download) : police, binaires et paquets npm ne seront pas récupérés.",
        INDENT + 2,
        p.warn,
      )
    }
    app.content.add(gap(app.renderer))
    app.content.add(line(app.renderer, t`${fg(p.rose)(bold("Entrée"))}${fg(p.text)(" pour lancer l'installation")}`, { indent: 1 }))
  }

  onKey(key: KeyEvent): void {
    if (key.name === "return") this.wiz.finish()
    else if (isQuit(key)) this.wiz.go(3)
  }
}

// ── Déroulé ─────────────────────────────────────────────────────────

export interface WizardRun {
  /** Répond avec les choix, ou null si l'assistant est annulé. */
  result: Promise<Answers | null>
  /** Annule l'assistant de l'extérieur (Ctrl+C, fermeture). */
  cancel(): void
}

export function runWizard(app: App, env: Env): WizardRun {
  let cancel: () => void = () => undefined
  const result = new Promise<Answers | null>((resolve) => {
    cancel = () => resolve(null)
    let mode: Answers["installMode"] = env.installMode
    let theme: Answers["theme"] = env.defaultEnv
    const selected = new Set(env.items.filter((i) => i.defaultOn).map((i) => i.id))

    const installable = (item: Item): boolean =>
      item.required || (mode === "user" ? item.user : item.system)
    const answers = (): Answers => ({
      installMode: mode,
      theme,
      selected: [...selected].filter((id) => {
        const item = env.items.find((i) => i.id === id)
        return Boolean(item && installable(item))
      }),
    })

    const wiz: Wizard = {
      go(n) {
        if (n < 0) {
          resolve(null)
          return
        }
        render(n)
      },
      finish() {
        resolve(answers())
      },
    }

    const modeChoices: Choice[] = [
      {
        value: "user",
        label: "Utilisateur — dossier personnel, aucun sudo",
        detail:
          "Doom, les outils et les serveurs LSP sont installés dans ~/.config et ~/.local. " +
          "Ce qui exige un administrateur (Emacs, compilateur C, Node.js) est signalé avec la commande exacte à lui transmettre.",
      },
      {
        value: "system",
        label: `Système — paquets via ${env.pkgManager}, sudo requis`,
        detail:
          "Les paquets sont installés avec le gestionnaire de la distribution. " +
          "Le mot de passe sudo est demandé au lancement de l'installation.",
        disabled: env.sudo ? undefined : "sudo n'est pas disponible sur cette machine.",
      },
    ]

    const themeChoices: Choice[] = []
    if (env.omarchy) {
      themeChoices.push({
        value: "omarchy",
        label: "Intégration Omarchy — suit le thème et la police Omarchy",
        detail:
          "install.sh configure omarchy-emacs : les couleurs sont régénérées à chaque changement de thème. " +
          "Tant que le thème courant n'est pas généré, le thème autonome yugen sert de repli.",
      })
    }
    themeChoices.push({
      value: "standalone",
      label: "Thème autonome yugen — clair, filtre rosé",
      detail: "doom-nord-light recouvert d'un léger filtre rosé : un voile, pas un déguisement.",
    })

    function render(n: number): void {
      // Mode imposé par --no-sudo / --system : l'étape du mode est sautée.
    if (env.modeLocked && n === 1) n = 2
      switch (n) {
        case 0:
          app.setScreen(new WelcomeScreen(app, env, wiz))
          break
        case 1:
          app.setScreen(
            new ChoiceScreen(
              app,
              wiz,
              "Mode d'installation",
              1,
              "Comment installer yugen ?",
              modeChoices,
              mode,
              (v) => {
                mode = v as Answers["installMode"]
              },
              0,
            ),
          )
          break
        case 2:
          app.setScreen(
            new ChoiceScreen(
              app,
              wiz,
              "Thème",
              2,
              "Quel thème appliquer à Emacs ?",
              themeChoices,
              theme,
              (v) => {
                theme = v as Answers["theme"]
              },
              env.modeLocked ? 0 : 1,
            ),
          )
          break
        case 3:
          app.setScreen(new PackagesScreen(app, wiz, env, selected, () => mode))
          break
        default:
          app.setScreen(new SummaryScreen(app, wiz, env, answers))
      }
    }

    render(0)
  })
  return { result, cancel: () => cancel() }
}
