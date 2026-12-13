# Direction Artistique — Terranova v2.0
## Studio Super Génial · juin 2026

> **Historique, ne fait plus foi pour la v2 (2026-12-13).** Ce document date de l'interface v1 Hotwire et s'adosse à la structure Basecamp ; « Terranova v2.0 » désigne ici une refonte de la v1, pas My Semisto v2, qui n'est plus la position produit (voir [`PRODUCT.md`](../PRODUCT.md) et [`design-direction-basecamp.md`](design-direction-basecamp.md)).

---

## L'idée centrale : *le carnet botanique de terrain*

Terranova n'est pas un outil SaaS. C'est l'outil d'une équipe qui travaille dehors, dans la terre, avec des plantes et des saisons. L'interface doit sentir cela — pas par des illustrations de feuilles partout, mais par un **registre visuel de carnet de terrain** : du papier léger, de l'encre, de la densité informative sans agitation. Calme mais vivant, comme un sous-bois en été.

La marque Prune reste. Elle est noble, rare dans les outils web, et elle sonne juste pour Semisto — l'encre violette des botanistes, pas le vert criard des apps "éco". Le vert travaille en arrière-plan : dans les pôles, dans les états de santé, jamais en brand principal.

---

## Les moves concrets

### 1. Typographie — Garamond pleinement assumé

**Ce qui change :** Garamond sort de son rôle timide (h3 seulement, `not-italic` dans les cartes) et devient la signature forte. Les noms de projets sont en **italic Garamond**, grands, avec du tracking négatif. Le hub name dans le header aussi.

Inter sort. Remplacé par **Instrument Sans** — géométrique doux avec des terminaisons légèrement humanistes, plus cohérent avec Garamond que Inter (trop froid). Un seul ajout Google Fonts (`Instrument+Sans:wght@400;500;600`), déjà la majorité des glyphes couverts.

Major Mono Display reste pour les accents rares : labels de pôle en version texte (plus de badge pill), code inline, IDs.

**Dans Tailwind 4 :** changer `--font-sans` dans `@theme`. Les classes `font-sans` de l'app héritent automatiquement.

```css
--font-sans: 'Instrument Sans', ui-sans-serif, system-ui, sans-serif;
```

---

### 2. Shell / navigation — header moins générique

**Ce qui change :** Le nom "Terranova" en header passe en italic Garamond (pas bold upright). La flèche `▾` actuelle disparaît — remplacée par un point `·` en plum-400, moins clipart. La nav principale reste horizontale mais les liens passent en Instrument Sans 500 (pas Inter 600 — un cran moins loud).

Le hub badge `rounded-full bg-brand-50` reste mais perd `px-3` au profit de `px-2.5` — plus compact. Sur mobile le hub name devient l'unique élément visible (header minimal).

Le **footer My Bar** : fond `bg-white/90 backdrop-blur-sm`, liens en `text-loam-400` (pas stone). L'utilisateur connecté passe en `font-semibold text-loam-800` — son nom est l'ancre de la barre.

**Implémentation Hotwire :** aucune JS nécessaire. Pure CSS.

---

### 3. Grille de projets — cartes sans badge pill

**Ce qui change :** le badge pill de pôle coloré en haut de carte (trop SaaS, trop Trello) est retiré. Remplacé par :

- Une **barre latérale gauche de 4px** en couleur pôle (`border-l-4`) — subtile, fonctionnelle.
- Le nom du pôle en `font-stencil text-xs uppercase tracking-widest` dans la couleur pôle — texte seul, pas de fond.
- Le titre en **Garamond italic** — c'est l'identité forte.

La carte garde son fond blanc, son `radius-xl` (14px), son ombre loam. Hover : `translate-y-0.5` + shadow renforcée (`shadow-card-hover`), transition `200ms easing-spring`.

**Grille :** `grid-cols-1 sm:grid-cols-2 lg:grid-cols-3`, gap-4. Pas de masonry — la densité régulière est plus lisible pour une app interne.

```html
<!-- Structure carte évoluée -->
<a href="…" class="group relative block rounded-xl border border-[--border-subtle]
                   bg-white p-5 shadow-card transition duration-200
                   hover:-translate-y-0.5 hover:shadow-card-hover"
   style="border-left: 4px solid [pole-hex]">
  <span class="font-stencil text-xs uppercase tracking-widest"
        style="color: [pole-hex]">design</span>
  <h3 class="mt-2 font-serif text-xl italic font-semibold tracking-tight text-brand-800">
    Jardin-forêt Yvoir
  </h3>
  <p class="mt-1.5 text-sm text-loam-500 leading-relaxed line-clamp-2">…</p>
</a>
```

---

### 4. Tuiles d'outils — exit les emoji

**Ce qui change :** les tuiles sur `show.html.erb` utilisent des emoji (📋 ✅ 🗂️). Ça fonctionne mais c'est informel. Remplacé par des **SVG inline minimalistes** 16×16 en `text-loam-400`, alignés avec le titre.

Style de tuile : `bg-white border border-[--border-subtle] rounded-lg p-4 hover:bg-brand-50 hover:border-brand-200 transition duration-fast`. Le titre passe en `font-sans text-sm font-500 text-loam-800 group-hover:text-brand-700`.

**Implémentation :** un partial Rails `_tool_icon.html.erb` qui switch sur `kind` — SVG paths inline, zéro dépendance externe.

---

### 5. Empty-states — la question vivante

**Ce qui change :** les empty-states actuels sont des `<p class="text-stone-500">Aucun projet pour l'instant</p>`. C'est la chose la plus visible d'une app neuve et la plus négligée.

Proposition : chaque empty-state pose une **question en Garamond italic** qui invite à l'action, avec une illustration SVG botanique simple (80–100px, amber-300) centrée au-dessus.

| Vue | Illustration | Titre | Sous-texte |
|-----|-------------|-------|-----------|
| Projets vides | Graine en germination | *Quel terrain commence ici ?* | Crée le premier projet de ce hub. |
| To-dos vides | Feuille simple | *La liste est vide — pour l'instant.* | Ajoute la première tâche ci-dessous. |
| Hey! vide | Soleil pâle | *Tu es à jour.* | Aucune notification en attente. |
| Messages vides | Plume d'encre | *Rien à lire ici.* | — |

**En Tailwind 4 :** `text-center py-16`, svg `mx-auto w-20 h-20 text-humus-300`, heading `font-serif text-xl italic text-brand-700 mt-4`, body `text-sm text-loam-400 mt-2 max-w-xs mx-auto`.

---

### 6. Listes to-do — densité juste

**Ce qui change :** la checkbox passe de `rounded-full` (cercle) à `rounded-[5px]` (carré arrondi) — un carré est plus stable visuellement dans une liste dense, et correspond au motif du DS existant pour les checkboxes formulaires.

Hauteur de ligne minimum : 36px. Séparateur : pas de `border-b` entre chaque item — un `space-y-1` suffit. Le séparateur visuel entre groupes : `text-xs font-semibold uppercase tracking-widest text-feuille-600` (vert forêt, pas stone).

Les tâches complètes : `line-through decoration-loam-300 text-loam-400` — le barré est léger, pas agressif.

**Sous-tâches :** `ml-6`, même style mais `text-sm` et checkbox `14px`. Identité visuelle cohérente, juste plus petite.

---

### 7. Hey! / Notifications — le Post-it amber

**Ce qui change :** la section "New for you" a déjà un fond `amber-50/40` dans le code actuel — c'est bien, mais timide. On l'assume : `bg-humus-50 border-humus-200`, label en `text-humus-700 uppercase tracking-widest font-semibold`. Le hover de row : `bg-humus-100/60`. Les autres sections restent `bg-white border-[--border-subtle]`.

Effet : le Post-it amber ressort clairement des sections grises. L'attention est dirigée naturellement.

---

### 8. Neutrals — exit stone, enter Loam

**La décision la plus impactante sans toucher à la brand.** `text-stone-*` et `bg-stone-*` partout dans les vues (100+ occurrences). Remplacer par `text-loam-*` et `bg-loam-*`. Le Loam est légèrement plus chaud que stone — pas de différence criante, mais cohérence avec le canvas beige existant.

**Migration :** global find-replace `stone-` → `loam-` dans les vues, après avoir déclaré la rampe `--color-loam-*` dans `@theme`. C'est la migration la plus safe : les valeurs sont proches, le risque de régression visuelle est minimal.

---

### 9. Shell / jump-menu Basecamp 5

**Le move :** Le wordmark « Terranova » passe en position **centrale** dans le header (flex `justify-content: center` sur le header, hub badge en `position: absolute; right`). Au clic, il ouvre un panneau déroulant ancré sous le centre (`left: 50%; transform: translateX(-50%)`), fond blanc, `--radius-2xl`, `--shadow-panel` renforcée. La flèche `▾` et la nav horizontale disparaissent du header — la navigation est entièrement dans le panneau.

**Structure du panneau (du haut vers le bas) :**

1. **5 tuiles destinations** en `grid-template-columns: repeat(5, 1fr)` — fond `--loam-50`, `--radius-lg`, icône SVG 20px au-dessus du label Instrument Sans 500. Hover : `--brand-50` / `--brand-200` border / `--brand-700` texte-icône. Les 5 destinations : Activité, Projets, Calendrier, Rapports, La totale.
2. **Champ de recherche** avec icône loupe inline à gauche, `border-color: --brand-600` + `--shadow-focus` dès l'ouverture (focus simulé). Placeholder FR : *« Rechercher ou aller à un projet, une personne, une page récente »*. En production : réutilise l'endpoint `/search` existant ou le futur endpoint Terranova — pas de nouvel endpoint.
3. **« Récemment visités »** en section-label caps + 5 lignes. Chaque ligne : pastille ronde 28px (avatar projet en couleur de pôle, ou icône grise pour pages système) + label `font-sans text-sm`. Première ligne en état `.is-active` (fond `--brand-50`).
4. **Séparateur** `1px --border-subtle`.
5. **« Projets — Voir tout »** : en-tête avec lien « Voir tout » `text-brand-600` + 1-2 lignes de projets.

**Implémentation Hotwire — contrôleur Stimulus `jump_menu_controller` :**

```javascript
// app/javascript/controllers/jump_menu_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["panel", "search", "trigger"]

  open() {
    this.panelTarget.hidden = false
    this.triggerTarget.setAttribute("aria-expanded", "true")
    this.searchTarget.focus()
  }

  close() {
    this.panelTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  toggle() {
    this.panelTarget.hidden ? this.open() : this.close()
  }

  // Ferme sur clic hors du panneau
  closeOnOutsideClick({ target }) {
    if (!this.element.contains(target)) this.close()
  }

  // Esc ferme
  handleKeydown({ key }) {
    if (key === "Escape") { this.close(); this.triggerTarget.focus() }
  }

  connect() {
    this._outsideClick = this.closeOnOutsideClick.bind(this)
    this._keydown = this.handleKeydown.bind(this)
    document.addEventListener("click", this._outsideClick)
    document.addEventListener("keydown", this._keydown)
  }

  disconnect() {
    document.removeEventListener("click", this._outsideClick)
    document.removeEventListener("keydown", this._keydown)
  }
}
```

**Dans le layout HTML :**

```erb
<header data-controller="jump-menu" data-action="click->jump-menu#closeOnOutsideClick:stop">
  <button data-jump-menu-target="trigger"
          data-action="click->jump-menu#toggle"
          aria-haspopup="true" aria-expanded="false"
          class="header-wordmark">
    Terranova <span class="wm-dot">·</span>
  </button>

  <div data-jump-menu-target="panel" hidden role="dialog" aria-modal="true" aria-label="Navigation rapide" class="jump-menu">
    <%# tuiles destinations, recherche, récents, projets %>
    <input data-jump-menu-target="search" type="search" …>
  </div>
</header>
```

**Accessibilité :** `aria-expanded` sur le trigger, `role="dialog" aria-modal="true"` sur le panneau, focus piégé au champ de recherche à l'ouverture, `Esc` ferme et retourne le focus au trigger. Typeahead optionnel en phase 2 (Turbo Frame `#jump-results` rechargé sur `input` avec debounce).

**Turbo-friendly :** le contrôleur se reconnecte à chaque navigation Turbo Drive grâce au cycle `connect/disconnect` standard. Pas de state global, pas d'event listener persistant entre pages.

---

## Ce qui ne change PAS

- La structure Basecamp (shell header + My Bar footer + outils par projet).
- Les couleurs de pôles (artichaud / grenade / mangue / myrtille) — inchangées.
- Les boutons pilule primaires — `radius-pill` justifié pour les CTA.
- Les ombres douces loam.
- Le canvas beige `#f7f5f2` en fond général.
- La philosophie Hotwire — aucune dépendance JS, tout en Turbo/Stimulus.

---

## Porte

Proposition v2.0. Michael tranche — oui/non/partiellement. Les tokens sont dans `docs/design-tokens.json`, le preview dans `docs/design-preview.html`. Aucun fichier `app/` n'a été touché.
