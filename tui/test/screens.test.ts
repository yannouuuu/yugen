// Rendu des écrans de l'assistant en mémoire : chaque étape est pilotée au
// clavier et son contenu est vérifié ligne à ligne.
//   bun test

import { describe, expect, test } from "bun:test"
import { KeyCodes, createTestRenderer, type TestRenderer } from "@opentui/core/testing"
import { defaultAnswers, type Answers, type Env } from "../src/env.ts"
import { ProgressScreen } from "../src/progress.ts"
import { runWizard } from "../src/screens.ts"
import { App } from "../src/ui.ts"

const ENV: Env = {
  pkgManager: "pacman",
  distro: "Arch / Omarchy (pacman)",
  sudo: true,
  omarchy: true,
  emacs: "31.1",
  emacsOk: true,
  modeLocked: false,
  installMode: "user",
  defaultEnv: "omarchy",
  noDownload: false,
  skipSync: false,
  aurHelper: "yay",
  items: [
    { id: "base", group: "base", label: "Outils de base Doom", detail: "git, ripgrep, fd, clang, make", required: true, defaultOn: true, installed: true, user: false, system: true },
    { id: "emacs", group: "base", label: "Emacs ≥ 29.1", detail: "L'éditeur lui-même", required: true, defaultOn: true, installed: true, user: false, system: true },
    { id: "lsp_c", group: "lang", label: "C / C++ (clangd)", detail: "Serveur clangd pour le C", required: false, defaultOn: true, installed: true, user: false, system: true },
    { id: "lsp_python", group: "lang", label: "Python (pyright)", detail: "pyright-langserver", required: false, defaultOn: true, installed: false, user: true, system: true },
    { id: "lsp_ts", group: "lang", label: "TypeScript / JavaScript", detail: "typescript-language-server", required: false, defaultOn: true, installed: false, user: true, system: true },
    { id: "java", group: "lang", label: "Java (JDK + jdtls)", detail: "jdk-openjdk, jdtls via yay", required: false, defaultOn: false, installed: false, user: false, system: true },
    { id: "lsp_sql", group: "lang", label: "SQL (sqls)", detail: "sqls via yay", required: false, defaultOn: false, installed: false, user: true, system: true },
    { id: "font", group: "tools", label: "Police JetBrainsMono Nerd Font", detail: "Téléchargée dans ~/.local/share/fonts", required: false, defaultOn: true, installed: false, user: true, system: true },
    { id: "tools", group: "tools", label: "Formateurs et linters", detail: "shfmt, shellcheck, black, pytest", required: false, defaultOn: false, installed: false, user: false, system: true },
  ],
  notes: [],
}

const KEYS: Record<string, string> = {
  return: KeyCodes.RETURN,
  escape: KeyCodes.ESCAPE,
  down: KeyCodes.ARROW_DOWN,
  up: KeyCodes.ARROW_UP,
  space: " ",
}

async function open(width = 80, height = 24): Promise<{ setup: TestRenderer; app: App }> {
  const setup = await createTestRenderer({ width, height })
  return { setup, app: new App(setup.renderer) }
}

async function frame(setup: TestRenderer): Promise<string[]> {
  await setup.renderOnce()
  return setup.captureCharFrame().split("\n").map((l) => l.trimEnd())
}

async function press(setup: TestRenderer, ...keys: string[]): Promise<string[]> {
  for (const k of keys) {
    setup.mockInput.pressKey(KEYS[k] ?? k)
    // Échap seul n'est résolu qu'après un court délai par l'analyseur.
    if (k === "escape") await Bun.sleep(30)
  }
  return frame(setup)
}

const text = (lines: string[]): string => lines.join("\n")

describe("assistant yugen", () => {
  test("écran d'accueil", async () => {
    const { setup, app } = await open()
    try {
      void runWizard(app, ENV).result
      const l = await frame(setup)
      expect(text(l)).toContain("yugen · 幽玄")
      expect(text(l)).toContain("1/5")
      expect(text(l)).toContain("Arch / Omarchy (pacman)")
      expect(text(l)).toContain("31.1 ✓")
      expect(text(l)).toContain("détecté")
      expect(text(l)).toContain("entrée commencer")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("déroulé complet : mode, thème, paquets, récapitulatif", async () => {
    const { setup, app } = await open()
    try {
      const done = runWizard(app, ENV).result
      await frame(setup)
      let l = await press(setup, "return")
      expect(text(l)).toContain("Mode d'installation")
      expect(text(l)).toContain("Utilisateur")
      // Système (sudo disponible) : le curseur descend puis valide.
      l = await press(setup, "down", "return")
      expect(text(l)).toContain("Thème")
      l = await press(setup, "return")
      expect(text(l)).toContain("Paquets à installer")
      expect(text(l)).toContain("4/5")
      expect(text(l)).toContain("[x] Outils de base Doom")
      expect(text(l)).toContain("installé")
      // Décocher Python (3ᵉ élément), cocher Java (6ᵉ), puis valider.
      l = await press(setup, "down", "down", "down", "space")
      expect(text(l)).toContain("[ ] Python (pyright)")
      l = await press(setup, "down", "down", "space")
      expect(text(l)).toContain("[x] Java (JDK + jdtls)")
      l = await press(setup, "return")
      expect(text(l)).toContain("Récapitulatif")
      expect(text(l)).toContain("Système")
      expect(text(l)).toContain("Ignorés : Python (pyright)")
      l = await press(setup, "return")
      const answers = (await done) as Answers | null
      expect(answers?.installMode).toBe("system")
      expect(answers?.theme).toBe("omarchy")
      expect(answers?.selected).toContain("java")
      expect(answers?.selected).not.toContain("lsp_python")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("retour en arrière et annulation", async () => {
    const { setup, app } = await open()
    try {
      const done = runWizard(app, ENV).result
      await frame(setup)
      await press(setup, "return", "escape")
      let l = await frame(setup)
      expect(text(l)).toContain("yugen · 幽玄")
      await press(setup, "escape")
      expect(await done).toBeNull()
    } finally {
      setup.renderer.destroy()
    }
  })

  test("les paquets non installables restent décochés", async () => {
    const { setup, app } = await open()
    try {
      const done = runWizard(app, ENV).result
      await frame(setup)
      await press(setup, "return", "return")
      // Mode utilisateur : Java n'y est pas installable, il reste décoché.
      await press(setup, "down", "down", "down", "down", "down", "space")
      const l = await press(setup, "return")
      expect(text(l)).not.toContain("[x] Java")
      await press(setup, "return")
      const answers = (await done) as Answers | null
      expect(answers?.selected).not.toContain("java")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("mode imposé par une option : l'étape du mode est sautée", async () => {
    const { setup, app } = await open()
    try {
      const done = runWizard(app, { ...ENV, modeLocked: true, installMode: "system" }).result
      await frame(setup)
      let l = await press(setup, "return")
      expect(text(l)).toContain("Thème")
      l = await press(setup, "escape")
      expect(text(l)).toContain("yugen · 幽玄")
      await press(setup, "return", "return", "return", "return")
      const answers = (await done) as Answers | null
      expect(answers?.installMode).toBe("system")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("réponses par défaut", () => {
    const a = defaultAnswers(ENV)
    expect(a.installMode).toBe("user")
    expect(a.theme).toBe("omarchy")
    expect(a.selected).toContain("base")
    expect(a.selected).toContain("lsp_python")
    expect(a.selected).not.toContain("java")
  })

  test("terminal court : la consigne reste visible", async () => {
    const { setup, app } = await open(64, 16)
    try {
      const env: Env = { ...ENV, notes: ["Une remarque assez longue pour occuper une ligne du terminal."] }
      void runWizard(app, env).result
      const l = await frame(setup)
      // L'environnement et la consigne priment sur les explications.
      expect(text(l)).toContain("Arch / Omarchy (pacman)")
      expect(text(l)).toContain("Entrée pour commencer")
      expect(text(l)).not.toContain("L'assistant demande")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("terminal trop petit", async () => {
    const { setup, app } = await open(40, 10)
    try {
      void runWizard(app, ENV).result
      const l = await frame(setup)
      expect(text(l)).toContain("Terminal trop petit")
    } finally {
      setup.renderer.destroy()
    }
  })
})

describe("écran d'installation", () => {
  const PLAN = "Dépendances|Configuration|Doom Emacs|Compilation"

  test("étape en cours, journal, rail et compteur", async () => {
    const { setup, app } = await open()
    try {
      const screen = new ProgressScreen(app, { env: ENV, answers: defaultAnswers(ENV) })
      app.setScreen(screen)
      screen.ingest(`YUGEN\tplan\t${PLAN}`)
      screen.ingest("YUGEN\tsection\tDépendances système (pacman)")
      screen.ingest("YUGEN\tstep\tClonage de Doom Emacs…")
      screen.ingest("YUGEN\tlive\tCloning into '~/.config/emacs'...")
      screen.ingest("YUGEN\twarn\tMise à jour ignorée")
      screen.ingest("YUGEN\tlog\t/tmp/log")
      for (let i = 0; i < 20; i++) screen.tickNow(50)
      const l = await frame(setup)
      expect(text(l)).toContain("Clonage de Doom Emacs")
      expect(text(l)).toContain("Cloning into")
      expect(text(l)).toContain("1 avertissement")
      expect(text(l)).toContain("1/4")
      expect(text(l)).toContain("━")
      // La section suivante fait avancer le compteur.
      screen.ingest("YUGEN\tsection\tDoom Emacs")
      screen.ingest("YUGEN\tstep\tClonage de Doom Emacs…")
      const l2 = await frame(setup)
      expect(text(l2)).toContain("2/4")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("bilan de réussite", async () => {
    const { setup, app } = await open()
    try {
      const screen = new ProgressScreen(app, { env: ENV, answers: defaultAnswers(ENV) })
      app.setScreen(screen)
      screen.ingest(`YUGEN\tplan\t${PLAN}`)
      screen.ingest("YUGEN\tstep\tdoom sync")
      screen.ingest("YUGEN\tinfo\tune note")
      screen.ingest("YUGEN\tlog\t/tmp/log")
      screen.finish({ code: 0, logDir: "/tmp/log" })
      const l = await frame(setup)
      expect(text(l)).toContain("yugen est prêt")
      expect(text(l)).toContain("doom doctor")
      expect(text(l)).not.toContain("une note")
    } finally {
      setup.renderer.destroy()
    }
  })

  test("bilan d'échec avec avertissements et journal", async () => {
    const { setup, app } = await open()
    try {
      const screen = new ProgressScreen(app, { env: ENV, answers: defaultAnswers(ENV) })
      app.setScreen(screen)
      screen.ingest("YUGEN\tstep\tdoom sync")
      screen.ingest("YUGEN\tfail\tdoom sync")
      screen.ingest("YUGEN\twarn\tErreur de compilation")
      screen.ingest("YUGEN\tlog\t/tmp/log")
      screen.finish({ code: 1, logDir: "/tmp/log" })
      const l = await frame(setup)
      expect(text(l)).toContain("s'est arrêtée")
      expect(text(l)).toContain("doom sync")
      expect(text(l)).toContain("● Erreur de compilation")
      expect(text(l)).toContain("journal : /tmp/log")
    } finally {
      setup.renderer.destroy()
    }
  })
})
