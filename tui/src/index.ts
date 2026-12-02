// Point d'entrée de l'interface OpenTUI de yugen.
//
//   bun src/index.ts --env <environnement.json> --out <réponses> --repo <dépôt> [--yes]
//
// 1. Affiche l'assistant (environnement, mode, thème, paquets, récapitulatif).
// 2. Écrit les réponses (--out) au format KEY=VALUE, lues par install.sh.
// 3. Lance `install.sh --worker` terminal rendu (pour sudo), en affichant la
//    progression dans l'interface, puis montre le bilan.
//
// Codes de sortie : 0 installation réussie, 130 assistant annulé,
// autre code : échec (celui du travailleur, ou 2 pour une erreur interne).

import { writeFileSync } from "node:fs"
import { createCliRenderer, type KeyEvent } from "@opentui/core"
import { defaultAnswers, readEnv, type Answers, type Env } from "./env.ts"
import { interruptWorker, runInstall } from "./progress.ts"
import { App } from "./ui.ts"
import { runWizard } from "./screens.ts"

interface Args {
  env: string
  out: string
  repo: string
  yes: boolean
}

function parseArgs(argv: string[]): Args {
  const args: Partial<Args> = {}
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === "--env") args.env = argv[++i]
    else if (a === "--out") args.out = argv[++i]
    else if (a === "--repo") args.repo = argv[++i]
    else if (a === "--yes" || a === "-y") args.yes = true
  }
  if (!args.env || !args.out || !args.repo) {
    throw new Error("usage : index.ts --env FICHIER --out FICHIER --repo DOSSIER [--yes]")
  }
  return { env: args.env, out: args.out, repo: args.repo, yes: Boolean(args.yes) }
}

/** Réponses au format attendu par install.sh (une KEY=VALUE par ligne). */
export function formatAnswers(env: Env, answers: Answers): string {
  const lines = [`YUGEN_INSTALL_MODE=${answers.installMode}`, `YUGEN_ENV=${answers.theme}`]
  for (const item of env.items) lines.push(`YUGEN_SEL_${item.id.toUpperCase()}=${answers.selected.includes(item.id) ? 1 : 0}`)
  return lines.join("\n") + "\n"
}

async function main(): Promise<number> {
  const args = parseArgs(process.argv.slice(2))
  const env = readEnv(args.env)

  const renderer = await createCliRenderer({ exitOnCtrlC: false, exitSignals: [] })
  let exitCode = 0
  let cancelled = false
  const app = new App(renderer)
  /** Annule l'assistant s'il est affiché, puis ferme l'interface. */
  let cancelWizard: () => void = () => undefined
  const quit = (): void => {
    cancelled = true
    cancelWizard()
    renderer.destroy()
  }

  // Ctrl+C : transmis au travailleur s'il tourne, sinon on annule proprement.
  const onSigint = (): void => {
    if (!interruptWorker()) quit()
  }
  const onSigterm = (): void => {
    if (!interruptWorker()) quit()
  }
  process.on("SIGINT", onSigint)
  process.on("SIGTERM", onSigterm)
  renderer.keyInput.on("keypress", (key: KeyEvent) => {
    if (key.ctrl && key.name === "c") onSigint()
  })

  try {
    // Laisse le temps au terminal de répondre à la requête de thème (fond clair ou sombre).
    await renderer.waitForThemeMode(150)
    let answers: Answers | null = null
    if (args.yes) {
      answers = defaultAnswers(env)
    } else {
      const wizard = runWizard(app, env)
      cancelWizard = wizard.cancel
      answers = await wizard.result
    }
    if (cancelled || !answers) {
      exitCode = 130
    } else {
      writeFileSync(args.out, formatAnswers(env, answers), { mode: 0o600 })
      // L'écran de bilan reste affiché jusqu'à ce que l'utilisateur le quitte.
      let markClosed = (): void => undefined
      const closed = new Promise<void>((resolve) => {
        markClosed = resolve
      })
      const result = await runInstall(app, { repo: args.repo, answersPath: args.out, env, answers, onClose: markClosed })
      exitCode = result.code ?? 2
      await closed
    }
  } finally {
    process.off("SIGINT", onSigint)
    process.off("SIGTERM", onSigterm)
    renderer.destroy()
    await renderer.closed.catch(() => undefined)
  }
  return exitCode
}

main()
  .then((code) => process.exit(code))
  .catch((err) => {
    process.stderr.write(`yugen-tui : ${err instanceof Error ? err.stack ?? err.message : String(err)}\n`)
    process.exit(2)
  })
