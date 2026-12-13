# Mouvement et manipulation — le contrat de Terranova

> **Historique, ne fait plus foi pour la v2 (2026-12-13).** Ce document date de l'interface v1 Hotwire et s'adosse à la lignée Basecamp, qui n'est plus la position produit (voir [`PRODUCT.md`](../PRODUCT.md) et [`design-direction-basecamp.md`](design-direction-basecamp.md)).

> **Statut** (v1) : prescriptif, comme [`design-direction-basecamp.md`](design-direction-basecamp.md), dont ce document est la suite manquante. Celui-là dit à quoi Terranova ressemble ; celui-ci dit comment il **bouge**, et comment on **manipule** ce qu'il montre.
>
> **Origine** : passe du 2026-08-28, demandée par Michael avant la feature « glisser une tâche dans une autre ». Cinq sources examinées à sa demande : [beautifului.dev](https://beautifului.dev), [beui.dev](https://beui.dev), [rareui.com](https://rareui.com), [transitions.dev](https://transitions.dev), [ui.shadcn.com](https://ui.shadcn.com).

---

## Partie 0 — Ce que j'ai pris, ce que j'ai laissé

Trois des cinq sources sont des bibliothèques de composants **React + Framer Motion**, distribuées par le registre shadcn. Terranova est Hotwire — Turbo, Stimulus, importmap, zéro React (invariant d'ISA). On n'y prend donc aucune ligne de code, et ce n'est pas une perte : ce qu'elles ont d'utile est du **vocabulaire de geste**, qui se réimplémente en CSS et en trente lignes de Stimulus.

| Source | Ce que j'en tire | Ce que je laisse, et pourquoi |
|---|---|---|
| **transitions.dev** | **L'essentiel de cette passe.** Une échelle de tokens de mouvement *nommée par l'usage*, du CSS portable sans dépendance, et une garde `prefers-reduced-motion` livrée avec chaque transition plutôt qu'ajoutée après coup. | Le CLI et le compte payant. On copie la doctrine, pas l'outillage — et l'installation passerait par `npx`, banni ici (bun/bunx, règle du projet). |
| **beui.dev** | Le geste de la **feuille tirable** (poignée, points d'ancrage, inertie) et le principe du *layout partagé* : un élément qui change de place ne disparaît pas d'un endroit pour réapparaître ailleurs, il s'y **déplace**. | Les 111 composants. Morphing modals, dynamic island, bloom menus : c'est un langage de démonstration, pas celui d'un outil de travail où l'on passe la journée. |
| **beautifului.dev** | Les **états d'un agent** rendus lisibles (en cours / échoué / terminé sur une ligne) — utile pour Nova, à ranger pour plus tard. | Tout le reste : c'est une bibliothèque pour interfaces conversationnelles ; Terranova est une interface de **travail**. |
| **rareui.com** | Rien de directement transférable. Consigné parce qu'un « non » mesuré vaut mieux qu'un lien qu'on rouvrira. | Des composants d'effet (lettres qui tombent, orbes fluides) : contraire au principe 1 de notre direction — moins de logiciel, pas plus. |
| **ui.shadcn.com** | Deux principes qui traversent les frameworks : le **code ouvert** (on possède le composant, on ne l'enveloppe pas) et la **composition** (une interface prévisible pour l'équipe *et* pour un modèle). Terranova les applique déjà — partials partagés, `_subtask_list` rendu par deux fiches. | Les composants eux-mêmes (React), et le registre. |

**La leçon de la passe** : aucune de ces cinq sources ne dit quoi que ce soit du **glisser-déposer**. C'est le trou commun des bibliothèques de composants — le drag est une affaire de *feedback continu*, pas de composant, et il ne se distribue pas en copier-coller. La partie III ci-dessous est donc écrite d'après le relevé des outils qui le font bien (Things, Workflowy, Notion, Linear), pas d'après ces sources.

---

## Partie I — Le constat, mesuré

`application.css` **déclare** une échelle de mouvement depuis longtemps :

```css
--duration-instant: 80ms;  --duration-fast: 140ms;  --duration-base: 200ms;
--duration-slow: 320ms;    --duration-enter: 240ms;
--easing-default: cubic-bezier(0.25, 0.1, 0.25, 1);
--easing-spring:  cubic-bezier(0.34, 1.2, 0.64, 1);
--easing-exit:    cubic-bezier(0.4, 0, 0.6, 1);
```

Mesure du 2026-08-28 : **zéro** occurrence de `var(--duration-…)` dans la feuille, contre **27** déclarations `transition:` à durée codée en dur (`.12s`, `.15s`, `.16s`, `.18s`), plus quatre `duration-…` Tailwind éparpillées dans les vues. L'échelle existe, personne ne s'en sert. Trois valeurs à un cheveu l'une de l'autre — 120, 150, 160, 180 ms — ne sont pas des décisions : c'est du bruit, et il rend l'interface **imperceptiblement incohérente**, ce qui est la pire des incohérences : on la sent sans pouvoir la nommer.

`prefers-reduced-motion` n'apparaît que dans **7 fichiers**, toujours en rattrapage après une animation existante.

---

## Partie II — L'échelle adoptée

> **Mise à jour du 2026-08-28 (soir)** — Michael a installé les skills `transitions-dev` et `transitions-polish`. L'échelle ci-dessous n'est plus reconstituée de mémoire : elle est **celle du skill**, lue dans son `_root.css`, avec ses distances, ses échelles et ses flous que la première passe n'avait pas.

**La décision qui change tout : on adopte leurs NOMS, on ne mappe pas.** Nos tokens et les leurs se télescopent — `--duration-fast` vaut 140 ms chez nous et **250 ms** chez eux, `--duration-slow` 320 contre **400**. Garder les nôtres obligerait à réécrire chacun des 32 snippets, que le skill demande explicitement de coller *verbatim* (ils sont réglés et testés). Et le coût de bascule est **nul** : nos noms ont zéro utilisateur (partie I). On importe donc `_root.css` et on retire notre échelle morte — un renommage qui ne casse rien parce qu'il ne casse personne.

**Durées**

| Token | Valeur | Ce qu'il sert |
|---|---|---|
| `--duration-stagger` | 40 ms | Décalage d'un élément à l'autre dans une cascade |
| `--duration-micro` | 80 ms | Délai d'infobulle, segment de secousse, grande cascade |
| `--duration-quick` | 150 ms | **Fermetures** : modale, menu. Échange de texte. Apparition d'infobulle |
| `--duration-fast` | 250 ms | **Ouvertures** : modale, menu. Échange d'icône, onglets, glissement de page |
| `--duration-medium` | 350 ms | Fermeture d'un panneau, d'un toast |
| `--duration-slow` | 400 ms | Ouverture d'un panneau, révélation d'un squelette, vidage d'un champ |
| `--duration-very-slow` | 500 ms | Moments d'emphase : pastille, révélation de texte, coche de succès |

**Courbes**

| Token | Valeur | Ce qu'elle sert |
|---|---|---|
| `--ease-smooth-out` | `cubic-bezier(0.22, 1, 0.36, 1)` | Ouvertures, fermetures, glissements, redimensionnements, **changements de position** — le défaut |
| `--ease-in-out` | `ease-in-out` | Échange d'icône ou de texte, révélations |
| `--ease-out` | `ease-out` | Infobulle |
| `--ease-linear` | `linear` | Chatoiement, pulsation de squelette, rotation d'attente |
| `--ease-bounce` | `cubic-bezier(0.34, 1.36, 0.64, 1)` | Ce qui **arrive** : pastille qui apparaît |
| `--ease-bounce-strong` | `cubic-bezier(0.34, 3.85, 0.64, 1)` | Retour de survol appuyé (rebond d'avatar) |

**Distances, échelles, flous** — `--distance-micro` 4 px · `--distance-small` 6 px · `--distance-base` 8 px · `--distance-medium` 12 px · `--distance-large` 30 px · `--scale-large` 0,96 → `--scale-tiny` 0,99 · `--blur-small` 2 px · `--blur-medium` 3 px · `--blur-large` 8 px. Ce sont eux qui manquaient le plus : nos animations maison inventaient leurs déplacements au pixel près, et « 6 px ici, 10 px là » est exactement le bruit décrit en partie I, en version spatiale.

**Trois règles, et elles ne se négocient pas.**

1. **Une durée écrite en clair est un défaut.** Toute `transition` ou `animation` nomme un token. On choisit par **l'usage, jamais par le nombre** : une fermeture de modale relevée à 300 ms devient `--duration-quick` (150 ms) parce que les deux sont « fermeture de modale ». Une valeur dont l'usage ne correspond à **aucun** token reste telle quelle et se signale — on ne force pas une substitution parce qu'un nombre est proche.
2. **On anime ce qui compose : `transform` et `opacity`.** Animer `height`, `top`, `width` ou une position de masque repeint l'élément à chaque image ; translater est visuellement identique et se compose sur le GPU. Pour une hauteur, `grid-template-rows: 0fr → 1fr`.
3. **Chaque animation naît avec sa garde.** Le bloc `@media (prefers-reduced-motion: reduce)` s'écrit dans le même geste que l'animation, pas dans la passe d'accessibilité d'après — le skill en livre un avec chaque snippet, et le retirer casse l'audit. La règle est **l'état final immédiat**, jamais « rien ne se passe » : qui coupe le mouvement doit voir le résultat, pas perdre le retour.

**Ce que le skill couvre déjà et qu'on n'écrira pas nous-mêmes** : modale, menu, panneau, infobulle, accordéon, onglets glissants, toast, échange d'icône et de texte, coche de succès, secousse d'erreur, squelette, compteur. Terranova a un candidat vivant pour presque chacun. **Ce qu'il ne couvre pas — et c'est notre partie III** : le glisser-déposer.

## Partie III — Le vocabulaire de la manipulation

Ce que Terranova n'a pas encore, et qui manque le plus : **un langage du glisser**. Aujourd'hui, `todo_drag_controller` fait passer la ligne saisie à `opacity-40` et rien d'autre — pas de trait de dépôt, pas de cible allumée, pas d'atterrissage. On déplace à l'aveugle et on découvre le résultat après coup.

### Les quatre états d'un glisser

| État | Ce qu'on voit | Mouvement |
|---|---|---|
| **Saisi** | La ligne se soulève : `scale(.995)`, ombre `--shadow-card-hover`, opacité 0,6. Le reste de la liste ne bouge pas. | `--duration-micro`, `--ease-smooth-out` |
| **Survolé, entre deux lignes** | Un **filet** de 2 px à la couleur d'accent, pleine largeur de la voie, à la frontière visée. Un seul filet à l'écran, jamais deux. | Apparition `--duration-micro`, déplacement `--duration-fast` |
| **Survolé, cible d'accueil** | La ligne d'accueil **s'allume** (fond `--color-brand-50`, filet gauche 2 px) et le trait de dépôt s'**indente** de 32 px sous elle. La cible se lit comme un contenant. | `--duration-fast`, `--ease-smooth-out` |
| **Déposé** | Le trait disparaît, la ligne atterrit à sa place et **pulse** une fois (fond d'accent qui s'efface). C'est la seule confirmation nécessaire : pas de toast. | `--duration-very-slow`, `--ease-bounce` |

### Le modèle d'intention : **l'indentation, pas la mire**

Le réflexe est de découper la ligne d'accueil en trois zones — haut : avant, milieu : dedans, bas : après. **Il ne marche pas ici** : nos lignes font 28 px de haut (mesure de parité Basecamp), la zone du milieu ferait 11 px, et l'utilisateur passerait son temps à créer des sous-tâches en voulant réordonner. Une cible de 11 px n'est pas une cible.

Le geste juste est celui des outliners (Workflowy, Things, Notion) : **c'est le déplacement horizontal qui décide**. On glisse verticalement pour choisir *où*, on **pousse vers la droite** pour choisir *dedans*. L'indentation n'est pas une métaphore de l'imbrication — elle **est** l'imbrication, et le trait indenté sous une ligne allumée n'a besoin d'aucune légende.

- Seuil : **32 px** vers la droite depuis le point de saisie (un cran d'indentation), avec **8 px d'hystérésis** au retour — sans quoi un tremblement de souris fait clignoter l'intention.
- Ce qui accueille est **la ligne au-dessus du trait**, jamais celle qu'on survole : l'œil lit un trait indenté comme « rangé sous ce qui le précède ».
- Sans poussée, le comportement est **exactement celui d'aujourd'hui** — réordonner. La feature n'a rien à désapprendre.
- Le geste inverse — pousser vers la **gauche** depuis une sous-tâche — la ressort au rang de tâche. Un geste qui ne se défait pas par son symétrique n'est pas fini.

### Ce qui n'est pas négociable

- **Au doigt, on ne glisse pas.** Le drag HTML5 n'existe pas au tactile, et le mandat de parité l'a déjà tranché pour le réordonnancement : le déplacement passe par le menu ···. Toute imbrication au glisser doit donc avoir son **jumeau au clavier et au menu** — sinon la moitié des usages n'y a pas accès.
- **Aucune cible d'accueil ne ment.** Une ligne qui ne peut pas accueillir (une série, une tâche déjà sous-tâche si la profondeur est bornée à un cran) ne s'allume **pas**, et le curseur dit `no-drop`. Un contenant qui refuse après coup est pire qu'un contenant qui n'a jamais brillé.
- **Le serveur reste l'autorité.** Le DOM réarrangé au lâcher est une promesse d'affichage ; c'est le PATCH qui décide, et une réponse d'erreur remet la ligne d'où elle vient. La règle vit sur le modèle, jamais sur l'écran — l'API poste la même chose.

---

## Partie IV — Ce que cette passe laisse à faire

- [x] **Passe de raccord** (`transitions refine`) — **faite le 2026-08-28** : 36 déclarations `transition:` converties vers `--duration-quick` / `--duration-fast`, 3 laissées et nommées (le tiroir de filtres botanique, dont l'implémentation symétrique ne porte pas la paire ouverture/fermeture asymétrique que le contrat documente ; la barre de progression de rapprochement, dont le remplissage n'a aucun usage documenté). `.my-chevron` passe à l'échange d'icône. `reveal_controller.js` reste sur les tokens dépréciés — la migration changerait le ressenti d'une animation qui marche, et ça se décide, ça ne se glisse pas dans une passe mécanique.
- [ ] Importer `_root.css` du skill `transitions-dev` dans `application.css` et **retirer** l'échelle maison (5 durées, 3 courbes) : zéro utilisateur à casser, et les 32 snippets deviennent collables verbatim.
- [ ] Le vocabulaire de la partie III à écrire une fois, en classes utilitaires (`.tn-drag-lifted`, `.tn-drop-line`, `.tn-drop-target`, `.tn-landed`), et à faire consommer par les **huit** contrôleurs de glisser existants — `todo_drag`, `todolist_drag`, `subtask_reorder`, `card_drag`, `column_reorder`, `tools_reorder`, `vault_drag` (ex-`vault_sort`, renommé par #1177 le jour où il a gagné le rangement en plus du réordonnancement — et qui consomme désormais le vocabulaire), `folders_board` — qui répètent aujourd'hui chacun le même `opacity-40` et n'ont, aucun des huit, de trait de dépôt. Huit fois le même geste écrit huit fois : c'est là qu'un vocabulaire commun se paie.
