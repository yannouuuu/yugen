// Description de l'environnement, écrite par install.sh et lue par l'interface.

import { readFileSync } from "node:fs"

export interface Item {
  /** Identifiant renvoyé à install.sh (YUGEN_SEL_<ID>). */
  id: string
  /** Groupe d'affichage : « base », « lang » ou « tools ». */
  group: string
  label: string
  /** Ce que l'installeur met réellement en place. */
  detail: string
  /** Toujours installé, non décochable. */
  required: boolean
  /** Cochée par défaut. */
  defaultOn: boolean
  /** Déjà présent sur la machine. */
  installed: boolean
  /** Installable sans privilèges (mode utilisateur). */
  user: boolean
  /** Installable via le gestionnaire de paquets (mode système). */
  system: boolean
}

export interface Env {
  pkgManager: string
  distro: string
  sudo: boolean
  omarchy: boolean
  /** Version d'Emacs détectée, ou null. */
  emacs: string | null
  emacsOk: boolean
  /** --no-sudo / --system passé en option : le mode n'est pas modifiable. */
  modeLocked: boolean
  installMode: "user" | "system"
  defaultEnv: "omarchy" | "standalone"
  noDownload: boolean
  skipSync: boolean
  aurHelper: string | null
  items: Item[]
  /** Remarques affichées avant installation (distribution inconnue, etc.). */
  notes: string[]
}

export interface Answers {
  installMode: "user" | "system"
  theme: "omarchy" | "standalone"
  /** Identifiants des éléments cochés. */
  selected: string[]
}

export const GROUP_LABELS: Record<string, string> = {
  base: "Obligatoire",
  lang: "Langages & serveurs LSP",
  tools: "Confort",
}

export const GROUP_ORDER = ["base", "lang", "tools"]

export function readEnv(path: string): Env {
  return JSON.parse(readFileSync(path, "utf8")) as Env
}

/** Installable dans le mode donné (les éléments requis le sont toujours). */
export function installable(item: Item, mode: Answers["installMode"]): boolean {
  return item.required || (mode === "user" ? item.user : item.system)
}

/** Réponses par défaut (utilisé avec -y : pas d'assistant). */
export function defaultAnswers(env: Env): Answers {
  return {
    installMode: env.installMode,
    theme: env.defaultEnv,
    selected: env.items.filter((item) => item.defaultOn && installable(item, env.installMode)).map((item) => item.id),
  }
}
