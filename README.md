# java-tui-cockpit

[![CI](https://github.com/nkta/java-tui-cockpit/actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

Un environnement de développement **Java / Spring Boot entièrement dans le terminal**, organisé autour de
[Herdr](https://herdr.dev) : éditeur, agents IA, Git, Docker, revue de PR, API, AWS — tout tient dans
des onglets et des popups accessibles depuis `ctrl+b`.

L'installation est **non destructive et idempotente** sur **Ubuntu / Debian / WSL2** (`x86_64` et `arm64`) :
on peut relancer `install.sh` autant de fois qu'on veut, il ne réinstalle rien et n'écrase aucune configuration.

---

## Sommaire

- [Démarrage rapide](#démarrage-rapide)
- [Architecture](#architecture)
- [Raccourcis clavier](#raccourcis-clavier)
- [herdr-plus : projets et quick actions](#herdr-plus--projets-et-quick-actions)
- [Workflow de revue de code](#workflow-de-revue-de-code)
- [Options de `install.sh`](#options-de-installsh)
- [Sécurité](#sécurité)
- [Étapes post-installation](#étapes-post-installation)
- [Structure du dépôt](#structure-du-dépôt)

---

## Démarrage rapide

```bash
git clone https://github.com/nkta/java-tui-cockpit.git && cd java-tui-cockpit

# 1. Simulation : rien n'est installé, téléchargé ni écrit
./install.sh --dry-run

# 2. Installation
./install.sh
```

Puis rechargez le shell (`exec "$SHELL"`) et suivez les [étapes post-installation](#étapes-post-installation).

---

## Architecture

```text
┌──────────────────────────── Herdr (ctrl+b) ────────────────────────────┐
│ workspace "java-service"                                               │
│ ┌─ dev ───────────────────┐ ┌─ runtime ─────────┐ ┌─ ops ────────────┐ │
│ │ nvim .      │ agent IA  │ │ mvnd spring-boot  │ │ e1s  │ aws logs  │ │
│ │ (LazyVim)   ├───────────┤ │ :run   │ bruno-tui│ │      │ tail      │ │
│ │             │ mvnd      │ │        │ ./bruno  │ │      │           │ │
│ └─────────────┴───────────┘ └───────────────────┘ └──────────────────┘ │
│  popups : lazygit · lazydocker · gh dash · gh actions-dash · bruno-tui │
│           e1s · terminal scratch          plugins : herdr-plus, reviewr│
└────────────────────────────────────────────────────────────────────────┘
```

| Outil | Rôle | Dans Herdr | Installation |
|---|---|---|---|
| **Herdr** | Multiplexeur orienté agents IA (workspaces, onglets, panneaux) | — | `herdr.dev/install.sh` |
| **Neovim + LazyVim** | Éditeur : jdtls, DAP, tests, SQL, Octo | panneau `dev` | release GitHub → `~/.local/opt/nvim` |
| Agents IA (`claude`, `codex`, …) | Assistant de code, statut remonté à Herdr | panneau `dev`, `prefix+alt+1..9` | détectés ; `herdr integration install` |
| **mvnd** | Maven Daemon : builds et tests rapides | panneau `dev` / `runtime` | SDKMAN! |
| **Java** | JDK | — | SDKMAN! (si absent) |
| **lazygit** | Client Git | popup `prefix+g` | release GitHub |
| **lazydocker** | Conteneurs locaux | popup `prefix+d` | release GitHub |
| **Docker** | Moteur de conteneurs | — | **jamais installé**, seulement vérifié |
| **gh** + **gh-dash** | Tableau de bord PR / issues | popup `prefix+p` | APT officiel + extension |
| **gh-actions-dash** | Suivi GitHub Actions | popup `prefix+a` | extension gh |
| **octo.nvim** | Revue de PR dans Neovim | via `gh-dash` (`C`) | extra LazyVim `util.octo` |
| **herdr-reviewr** | Panneau de revue de diff | `prefix+r` | plugin Herdr |
| **herdr-plus** | Projets (workspaces déclaratifs) + quick actions | `prefix+o` / `prefix+k` | plugin Herdr |
| **herdr-nvim** | Intégration Neovim ↔ Herdr | — | plugin Herdr (désactivable) |
| **bruno-tui** | Client API (collections Bruno) | popup `prefix+b`, panneau `runtime` | build depuis les sources |
| **AWS CLI v2** | Accès AWS, SSO, logs CloudWatch | panneau `ops` | zip officiel → `~/.local/opt/aws-cli` |
| **session-manager-plugin** | Exec / port-forward ECS (requis par e1s) | — | `.deb` officiel AWS |
| **e1s** | TUI pour Amazon ECS | popup `prefix+w`, panneau `ops` | release GitHub |
| **Starship** | Prompt : profil/région AWS toujours visibles | shell | release GitHub |
| **zoxide** | `cd` intelligent (`z`) | shell | release GitHub |
| ripgrep, fd, fzf, jq, xclip… | Outils de base | — | APT |

**Modes Herdr** : *terminal* (les touches vont au panneau), *prefix* (`ctrl+b` puis une touche : actions,
popups, plugins), *navigate* (déplacement entre workspaces/panneaux). Un indice des raccourcis s'affiche si
l'on attend après `ctrl+b`.

---

## Raccourcis clavier

Préfixe : **`ctrl+b`** (noté `prefix`).

| Raccourci | Action |
|---|---|
| `prefix+1..9` | Aller à l'onglet *n* |
| `prefix+shift+1..9` | Aller au workspace *n* |
| `prefix+alt+1..9` | Focus sur l'agent IA *n* |
| `prefix+g` | Popup **lazygit** (85 % × 85 %) |
| `prefix+d` | Popup **lazydocker** (90 % × 85 %) |
| `prefix+p` | Popup **gh dash** — Pull Requests (90 % × 85 %) |
| `prefix+a` | Popup **gh actions-dash** (90 % × 85 %) |
| `prefix+b` | Popup **bruno-tui** (92 % × 90 %) |
| `prefix+w` | Popup **e1s** — ECS (90 % × 85 %) |
| `prefix+t` | Popup **terminal scratch** (80 % × 80 %) |
| `prefix+r` | **herdr-reviewr** : afficher / masquer le panneau de revue |
| `prefix+o` | **herdr-plus** : sélecteur de projets |
| `prefix+k` | **herdr-plus** : quick actions |

Raccourcis natifs de Herdr **déplacés** pour libérer ces touches :

| Action native | Défaut Herdr | Dans le cockpit |
|---|---|---|
| `goto` | `prefix+g` | `prefix+slash` |
| `previous_tab` / `next_tab` | `prefix+p` / `prefix+n` | `prefix+shift+left` / `prefix+shift+right` |
| `toggle_sidebar` | `prefix+b` | `prefix+shift+b` |
| `workspace_picker` | `prefix+w` | `prefix+space` |
| `resize_mode` | `prefix+r` | `prefix+shift+z` |
| `open_notification_target` | `prefix+o` | `prefix+shift+o` |
| `focus_pane_*` | `prefix+h/j/k/l` | `prefix+flèches` |

Dans **gh-dash** (section PR) : `C` ouvre la PR dans LazyVim avec Octo, `v` l'approuve.

La config est validée par `herdr config check` (aucun conflit de raccourci).

---

## herdr-plus : projets et quick actions

### Projet `java-service` (3 onglets)

`install.sh` dépose le modèle dans le dossier de config du plugin :

```bash
HP="$(herdr plugin config-dir cloudmanic.herdr-plus)"   # ~/.config/herdr/plugins/config/cloudmanic.herdr-plus
cp "$HP/projects/java-service.toml.example" "$HP/projects/mon-service.toml"
$EDITOR "$HP/projects/mon-service.toml"                 # name + working_dir
```

| Onglet | Panneaux |
|---|---|
| `dev` | `nvim .` (68 %) · split vertical : agent IA (`$COCKPIT_AGENT`, défaut `claude`) · split horizontal : `mvnd` |
| `runtime` | shell prêt pour `mvnd spring-boot:run` (55 %) · split vertical : `bruno-tui ./bruno` (45 %) |
| `ops` | `e1s` (60 %) · split vertical : shell pour `aws logs tail` (40 %) |

herdr-plus vérifie que tous les répertoires existent **avant** d'ouvrir quoi que ce soit.

### Quick actions par dépôt

Copiez le dossier dans chaque dépôt Java (il est versionné avec le projet) :

```bash
cp -r templates/herdr-plus/project-repo/.herdr-plus ~/code/my-org/my-service/
```

Elles apparaissent sous l'en-tête **Project** de `prefix+k` lorsqu'on lance herdr-plus depuis ce dépôt.

| Action | Type | Effet |
|---|---|---|
| Maven (mvnd) | `select` | `test`, `test-compile`, `clean verify -DskipTests`, `clean verify`, `spring-boot:run -Dspring-boot.run.profiles=local` |
| Test JUnit ciblé | `form` | `mvnd test -Dtest=<saisie>` |
| PR — Ouvrir en worktree | `form` | voir [revue de code](#workflow-de-revue-de-code) |
| PR — Supprimer un worktree | `select` (liste dynamique des `pr-*`) | refuse si des fichiers suivis sont modifiés |
| API — bruno-tui | `command` | `bruno-tui ./bruno` à la racine du dépôt |
| Docker — Compose | `select` | `up -d`, `up -d --build`, `logs -f --tail=100`, `ps`, `restart`, `down`, `down -v` |
| Docker — Nettoyage rapide | `command` | `docker system prune -f` |
| AWS — Login SSO & e1s | `select` (`dev`, `staging`, `prod-readonly`) | `sts get-caller-identity` → `aws sso login` si besoin → `e1s` |
| AWS — Streamer CloudWatch | `select` + invites | profil → log group (fzf) → filtre optionnel → `aws logs tail --follow` |

> **Format** : herdr-plus lit **un fichier TOML par action** dans `.herdr-plus/quick-actions/` ; chaque action a
> une seule valeur `{{.Value}}` (option choisie ou saisie). Les saisies libres ne sont **jamais interpolées**
> dans la commande : herdr-plus les ajoute comme dernier argument échappé. La logique plus riche
> (worktrees, AWS) vit dans `.herdr-plus/scripts/*.sh`, vérifiés par ShellCheck en CI.

---

## Workflow de revue de code

```text
 prefix+p          C                 quick action / gh-dash          prefix+r
 gh-dash  ──▶  LazyVim + Octo  ──▶  git worktree isolé  ──▶  herdr-reviewr  ──▶  v (approve)
```

1. **Trier** : `prefix+p` ouvre `gh dash`. Sections *Mes Pull Requests* et *À relire*.
2. **Lire / commenter** : `C` lance `nvim -c ":silent Octo pr edit <n>"` dans le clone local
   (`repoPaths` : `~/code/<owner>/<repo>`). Commentaires, suggestions et review se font dans Octo.
3. **Tester sans toucher à sa branche** : quick action *PR — Ouvrir en worktree* (`prefix+k`) :
   - `git fetch origin "+pull/<n>/head:pr-<n>"` puis `git worktree add ../<repo>-pr-<n>` (si absent) ;
   - copie, sans écraser et uniquement s'ils existent : `.env`, `.env.local`, `bruno/.env`, `.neoconf.json`,
     `src/main/resources/application-local.{yml,properties}` ;
   - ouvre un **nouvel onglet Herdr** `pr-<n>` dans le worktree avec LazyVim + Octo
     (`herdr tab create --cwd … --label pr-<n>` puis `herdr pane run …`).
   On peut y lancer `mvnd verify`, l'application, ses requêtes Bruno — sans `git stash`.
4. **Diff** : `prefix+r` affiche le panneau **herdr-reviewr**.
5. **Approuver** : `v` dans gh-dash (`gh pr review --approve`) ou depuis Octo.
6. **Nettoyer** : quick action *PR — Supprimer un worktree* (vérifie `git diff --quiet` et
   `git diff --cached --quiet`, puis `git worktree remove --force` et `git branch -D pr-<n>`).

---

## Options de `install.sh`

```text
-n, --dry-run        Simulation : aucune installation, téléchargement ou écriture disque
-f, --force-update   Réinstalle / met à jour binaires, extensions gh et plugins Herdr présents
    --no-herdr-nvim  N'installe pas ChmaraX/herdr-nvim
-h, --help           Aide complète
```

| Étiquette | Signification |
|---|---|
| `[INSTALL]` | élément absent, installé |
| `[UPDATE]` | élément présent, mis à jour (`--force-update`) |
| `[KEEP]` | élément présent, conservé |
| `[SKIP]` | étape non applicable (agent absent, option…) |
| `[CONFIG]` | écriture d'une configuration |
| `[WARN]` | action manuelle recommandée |

Garanties :

- **Configurations protégées** : si `~/.config/herdr/config.toml`, `~/.config/gh-dash/config.yml` ou
  `~/.config/starship.toml` existe, il est conservé et le modèle est écrit à côté sous
  `<fichier>.cockpit.new` à fusionner à la main.
- `~/.config/nvim` existant : conservé tel quel (LazyVim n'est cloné que s'il est absent).
- Shell : un unique bloc `# >>> java-cockpit >>>` … `# <<< java-cockpit <<<` ajouté à `~/.bashrc` et/ou
  `~/.zshrc` s'il n'y est pas déjà (PATH, SDKMAN!, Starship, zoxide). Supprimer le bloc suffit à le désactiver.
- Gitignore global : `.env`, `.env.local`, `bruno/.env`, `.neoconf.json` ajoutés sans doublon ; un
  `core.excludesfile` déjà configuré est respecté.
- Binaires dans `~/.local/{bin,opt,src}` ; `sudo` n'est utilisé que pour APT (paquets, `gh`, `session-manager-plugin`).
- **Docker n'est jamais installé** : seule la présence de `docker` et la réponse du daemon sont vérifiées.
- `java` et `mvnd` ne sont installés via SDKMAN! que s'ils sont absents du `PATH`.

---

## Sécurité

- **Zéro secret dans Git.** `.env*`, `bruno/.env`, `application-local.*` et `.neoconf.json` sont ignorés
  globalement et par ce dépôt. Les identifiants AWS passent par **SSO** (`aws configure sso`), jamais par des
  clés statiques. Le prompt Starship affiche **en permanence** le profil et la région AWS en jaune gras pour
  éviter de confondre `dev` et `prod`.
- **Figer les plugins Herdr.** La place de marché Herdr **n'audite pas** les plugins et ne les **confine pas** :
  un plugin s'exécute avec vos droits et son étape de build tourne à l'installation. Relisez le code, puis
  épinglez un tag ou un commit :

  ```bash
  HERDR_PLUS_REF=<commit> HERDR_REVIEWR_REF=<commit> HERDR_NVIM_REF=<commit> ./install.sh
  # équivaut à : herdr plugin install <owner/repo> --ref <commit>
  ```

  `install.sh` émet un `[WARN]` pour chaque plugin installé sans révision figée.
- Les scripts téléchargés (Herdr, SDKMAN!) sont enregistrés dans un répertoire temporaire puis exécutés —
  jamais via `curl | sh` — et le répertoire est supprimé en fin d'exécution. Les binaires viennent des
  releases officielles GitHub / AWS.
- Le profil `prod-readonly` des quick actions rappelle qu'on ne pilote pas la production en écriture depuis
  le poste de dev.

---

## Étapes post-installation

```bash
exec "$SHELL"                                   # recharge PATH, SDKMAN!, Starship, zoxide

gh auth login                                   # puis, si l'install était sans auth :
gh extension install dlvhdr/gh-dash
gh extension install ryo246912/gh-actions-dash

aws configure sso                               # créer les profils dev / staging / prod-readonly

nvim                                            # 1er lancement : LazyVim installe plugins, jdtls, DAP
                                                # puis :checkhealth et :Lazy si besoin

herdr                                           # lancer le cockpit
herdr plugin config-dir cloudmanic.herdr-plus   # dossier de config herdr-plus (projects/, quick-actions/)
```

Si un fichier `*.cockpit.new` a été créé, comparez-le avec votre config (`nvim -d config.toml config.toml.cockpit.new`)
puis rechargez Herdr : `herdr server reload-config` (ou `prefix+shift+r`) et vérifiez avec `herdr config check`.

---

## Structure du dépôt

```text
.
├── install.sh                              # installateur (ShellCheck, set -euo pipefail)
├── configs/                                # modèles déployés par install.sh
│   ├── herdr/config.toml                   # raccourcis, popups, actions de plugins
│   ├── nvim/lazyvim.json                   # extras LazyVim (java, dap, test, sql, octo)
│   ├── gh-dash/config.yml                  # sections PR, repoPaths, raccourcis C / v
│   ├── starship/starship.toml              # aws (toujours visible), git_branch, java
│   └── git/ignore                          # entrées du gitignore global
├── templates/herdr-plus/
│   ├── projects/java-service.toml          # workspace 3 onglets
│   └── project-repo/.herdr-plus/           # à copier dans chaque dépôt Java
│       ├── quick-actions/*.toml            # une action par fichier (format herdr-plus)
│       └── scripts/*.sh                    # worktrees PR, AWS SSO / logs
└── .github/workflows/ci.yml                # shellcheck, syntaxe TOML/YAML/JSON, dry-run
```

## Licence

[MIT](LICENSE)
