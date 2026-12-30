---
name: My Semisto
description: L'atelier de la pépinière. Le système des maquettes v2, que le front React doit rejoindre.
colors:
  encre: "#2b2840"
  prune: "#5b5781"
  encre-douce: "#3c3956"
  texte-discret: "#6b6880"
  texte-sur-encre: "#cfcbe0"
  canevas: "#f6f2ea"
  halo-lilas: "#efe4f3"
  halo-peche: "#f6e6d6"
  surface: "#ffffff"
  fond-vide: "#fbf9f4"
  survol-liste: "#f3f1fa"
  bourgeon: "#dfe8b8"
  vert-action: "#3d7d42"
  vert-action-fort: "#264f2b"
  filet-champ: "#8a879c"
  piste-switch: "#d9d6e4"
  point-miel: "#e8b93a"
  alerte: "#b01a19"
  encre-editoriale: "#2f4a33"
  tuile-lavande: "#e6e3f3"
  tuile-ble: "#fbe9b7"
  tuile-rose: "#f6d9d6"
  tuile-pousse: "#e2ebc9"
  terre: "#efe2cf"
  ton-succes: "#264f2b"
  ton-attention: "#6b4f00"
  ton-erreur: "#8a1f1d"
  pole-design-fort: "#afbd00"
  pole-design-teinte: "#eef1c4"
  pole-design-texte: "#535b00"
  pole-academy-fort: "#b01a19"
  pole-academy-teinte: "#f6d9d6"
  pole-academy-texte: "#8a1f1d"
  pole-nursery-fort: "#ef9b0d"
  pole-nursery-teinte: "#fde7c2"
  pole-nursery-texte: "#7f4c00"
  pole-heroes-fort: "#234766"
  pole-heroes-teinte: "#dbe6f0"
  pole-heroes-texte: "#234766"
  pole-asso-fort: "#5b5781"
  pole-asso-teinte: "#e6e3f3"
  pole-asso-texte: "#4a4670"
  data-recettes: "#5b5781"
  data-depenses: "#e3b44f"
  data-prevu: "#c9c6d6"
typography:
  h1:
    fontFamily: Lato
    fontSize: 44px
    fontWeight: 900
    lineHeight: 1.08
    letterSpacing: -0.02em
  h1-mobile:
    fontFamily: Lato
    fontSize: 18px
    fontWeight: 900
    lineHeight: 1.1
  h2:
    fontFamily: Lato
    fontSize: 19px
    fontWeight: 900
    lineHeight: 1.2
    letterSpacing: -0.005em
  h3-carte:
    fontFamily: Lato
    fontSize: 17px
    fontWeight: 900
    lineHeight: 1.2
  corps:
    fontFamily: Lato
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.45
  courant:
    fontFamily: Lato
    fontSize: 14px
    fontWeight: 400
    lineHeight: 1.4
  secondaire:
    fontFamily: Lato
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.4
  pastille:
    fontFamily: Lato
    fontSize: 12px
    fontWeight: 700
    lineHeight: 1.2
  sur-titre:
    fontFamily: Lato
    fontSize: 11px
    fontWeight: 900
    lineHeight: 1.3
    letterSpacing: 0.12em
  chiffre:
    fontFamily: Lato
    fontSize: 30px
    fontWeight: 900
    lineHeight: 1
    fontFeature: "tnum"
  chiffre-sombre:
    fontFamily: Lato
    fontSize: 28px
    fontWeight: 900
    lineHeight: 1.1
    fontFeature: "tnum"
  bouton:
    fontFamily: Lato
    fontSize: 13.5px
    fontWeight: 700
    lineHeight: 1
  bouton-secondaire:
    fontFamily: Lato
    fontSize: 13px
    fontWeight: 700
    lineHeight: 1
  libelle:
    fontFamily: Lato
    fontSize: 12.5px
    fontWeight: 900
    lineHeight: 1.3
  editorial:
    fontFamily: EB Garamond
    fontSize: 30px
    fontWeight: 700
    lineHeight: 1.1
rounded:
  icone: 8px
  champ: 12px
  menu: 14px
  vide: 18px
  carte: 22px
  pilule: 999px
spacing:
  carte-x: 22px
  carte-y: 20px
  page-x: 56px
  page-haut: 32px
  sections: 26px
  reserve-bas: 110px
  page-max: 1180px
components:
  button-primary:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    typography: "{typography.bouton}"
    rounded: "{rounded.pilule}"
    height: 38px
    padding: 0 4px 0 16px
  button-primary-hover:
    backgroundColor: "{colors.encre-douce}"
    textColor: "{colors.surface}"
  button-primary-entete:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    rounded: "{rounded.pilule}"
    height: 29px
    padding: 0 3px 0 12px
  button-primary-pastille:
    backgroundColor: "{colors.bourgeon}"
    textColor: "{colors.encre}"
    rounded: "{rounded.pilule}"
    size: 30px
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.encre}"
    typography: "{typography.bouton-secondaire}"
    rounded: "{rounded.pilule}"
    height: 38px
    padding: 0 13px
  button-secondary-hover:
    backgroundColor: "{colors.canevas}"
    textColor: "{colors.encre}"
  button-danger:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.alerte}"
    typography: "{typography.bouton-secondaire}"
    rounded: "{rounded.pilule}"
    height: 38px
    padding: 0 13px
  button-icon:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.prune}"
    rounded: "{rounded.icone}"
    size: 29px
  button-creer:
    backgroundColor: "{colors.vert-action}"
    textColor: "{colors.surface}"
    typography: "{typography.bouton-secondaire}"
    rounded: "{rounded.icone}"
    height: 29px
    padding: 0 12px
  button-creer-hover:
    backgroundColor: "{colors.vert-action-fort}"
    textColor: "{colors.surface}"
  chip:
    backgroundColor: "{colors.tuile-lavande}"
    textColor: "{colors.encre-douce}"
    typography: "{typography.pastille}"
    rounded: "{rounded.pilule}"
    padding: 4px 10px
  chip-succes:
    backgroundColor: "{colors.tuile-pousse}"
    textColor: "{colors.ton-succes}"
    rounded: "{rounded.pilule}"
  chip-attention:
    backgroundColor: "{colors.tuile-ble}"
    textColor: "{colors.ton-attention}"
    rounded: "{rounded.pilule}"
  chip-erreur:
    backgroundColor: "{colors.tuile-rose}"
    textColor: "{colors.ton-erreur}"
    rounded: "{rounded.pilule}"
  chip-pole:
    backgroundColor: "{colors.pole-academy-teinte}"
    textColor: "{colors.pole-academy-texte}"
    typography: "{typography.pastille}"
    rounded: "{rounded.pilule}"
    padding: 4px 10px
  count-badge:
    backgroundColor: "{colors.alerte}"
    textColor: "{colors.surface}"
    rounded: "{rounded.pilule}"
    height: 18px
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.carte}"
    padding: 20px 22px
  stat-tile:
    backgroundColor: "{colors.tuile-lavande}"
    textColor: "{colors.encre}"
    typography: "{typography.chiffre}"
    rounded: "{rounded.carte}"
    padding: 16px 18px
  highlight-card:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    typography: "{typography.chiffre-sombre}"
    rounded: "{rounded.carte}"
    padding: 18px
  text-field:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.encre}"
    typography: "{typography.courant}"
    rounded: "{rounded.champ}"
    height: 40px
    padding: 0 12px
  search-select-menu:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.menu}"
    padding: 6px
  search-select-option-active:
    backgroundColor: "{colors.survol-liste}"
    textColor: "{colors.encre}"
  segmented-control:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.pilule}"
    padding: 3px
  segmented-control-actif:
    backgroundColor: "{colors.prune}"
    textColor: "{colors.surface}"
    rounded: "{rounded.pilule}"
    height: 30px
  filter-chip-actif:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    rounded: "{rounded.pilule}"
    height: 32px
  switch-actif:
    backgroundColor: "{colors.vert-action}"
    rounded: "{rounded.pilule}"
    width: 36px
    height: 22px
  switch-inactif:
    backgroundColor: "{colors.piste-switch}"
    rounded: "{rounded.pilule}"
    width: 36px
    height: 22px
  toast:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    rounded: "{rounded.menu}"
    padding: 12px 16px
  empty-state:
    backgroundColor: "{colors.fond-vide}"
    rounded: "{rounded.vide}"
    padding: 22px
---

# Design System: My Semisto

## Overview

**Creative North Star : « L'atelier de la pépinière »**

My Semisto est l'endroit où l'équipe de Semisto fait pousser ses projets de forêt comestible, ses formations et sa vie associative. L'interface ressemble à un atelier rangé un matin de printemps : un fond crème chaud, des cartes blanches posées sans bordure, de l'encre profonde pour ce qui compte, et une seule touche de vert tendre, le bourgeon, pour dire « c'est par ici ». Humeur : accueillant, vivant, simple.

Ce document décrit le système des **maquettes v2** (le canevas « My Semisto v2 : maquettes », écrans `StyleGuide` et `Mobile`), qui fait foi pour l'interface React. Le front React actuel s'en est écarté : chaque écran a recomposé ses boutons, ses champs et ses cartes en classes Tailwind. La règle est donc celle du guide de style des maquettes : **un écran se construit uniquement avec les pièces décrites ici**. Une pièce manque ? On l'ajoute d'abord ici et dans `frontend/src/ui`, avec son nom et sa règle, puis on l'utilise. Le guide vit dans le code à la route `design-system` de l'app React (servie sous `/app/design-system`, réservée aux admins du hub, ouverte depuis Adminland ; `/app/styleguide` y mène), rendu par les vrais composants et les jetons lus en direct dans `app.css`, pour qu'il ne vieillisse pas : une retouche faite sur une pièce ou un jeton se voit sur cette page et dans tout l'écran qui s'en sert. Un lint refusera les couleurs, tailles et ombres écrites en dur ; d'ici là, la relecture le fait.

`docs/design-tokens.json` reste le système de la marque Semisto (supports imprimés, site) ; pour l'application, ce sont ce document et les jetons de `frontend/src/styles/app.css` qui font foi.

Ce que le système refuse : l'outil comptable austère, le jargon, le formulaire brut (select natif, champ sans libellé, page blanche pendant un chargement), et l'interface générique « admin Tailwind » où tout est prune, tout est pilule de 44 px, tout est carte à filet gris.

**Caractéristiques clés :**
- Titres en Lato 900, grands et serrés ; le reste en Lato 400 et 700.
- Encre `#2b2840` pour l'action principale, avec sa pastille flèche bourgeon.
- Cartes blanches rayon 22, ombre douce, jamais de bordure ni de liseré coloré.
- Tuiles pastel pour les chiffres clés, une carte sombre pour le point fort de l'écran.
- Fond de page crème avec deux halos très doux, lilas et pêche.
- Chaque geste a une réponse visible (toast), chaque liste a un état vide qui invite à agir.

## Colors

Une couleur sert toujours le même rôle. Aucune autre valeur dans le code : uniquement ces jetons (`frontend/src/styles/app.css`, bloc « Maquettes v2 », plus les trios de pôles et les couleurs de données déjà présents).

### Primary
- **Encre** (`#2b2840`) : titres, texte fort, bouton principal, carte sombre, toast, pastille de filtre active, rail.
- **Prune** (`#5b5781`) : la couleur de la marque ; segment actif d'un contrôle segmenté, icône d'un bouton icône, liens, anneau de focus sur fond clair.
- **Bourgeon** (`#dfe8b8`) : l'accent unique. La pastille flèche du bouton principal, le lien « Annuler » d'un toast, l'anneau de focus sur fond encre, l'anneau de l'avatar de la personne connectée. Jamais en fond de surface.

### Secondary
- **Vert action** (`#3d7d42`, survol `#264f2b`) : les gestes de création et de connexion de l'en-tête (« + Nouvelle tâche », « Rejoindre » une visio), l'interrupteur activé, l'anneau de présence. Jamais deux boutons vert action dans une même zone ; le bourgeon, qui est un accent et non un bouton, ne compte pas pour cette règle.
- **Tuiles pastel, dans cet ordre** : Lavande `#e6e3f3` (1), Blé `#fbe9b7` (2, attention), Rose `#f6d9d6` (3, erreur), Pousse `#e2ebc9` (4, succès). Terre `#efe2cf` pour les congés et les saisons.
- **Pôles** : chaque pôle a un trio (fort, teinte, texte), le même partout. Design Labs artichaut `#afbd00`, Academy grenade `#b01a19`, Nursery mangue `#ef9b0d`, Food Forest Heroes myrtille `#234766`, Vie associative prune `#5b5781`.
- **Données** : recettes prune `#5b5781`, dépenses miel `#e3b44f`, prévu brume `#c9c6d6`.
- **Alerte** (`#b01a19`) : le seul rouge fort. Compteurs, bouton danger, contour et message d'un champ en erreur, date en retard. Le ton erreur `#8a1f1d` sert au texte sur la tuile rose.

### Neutral
- **Encre douce** (`#3c3956`) : texte des pastilles neutres, légendes posées sur une tuile pastel ou terre, survol des boutons encre.
- **Texte discret** (`#6b6880`) : métadonnées, descriptions, en-têtes de tableau, texte indicatif des champs, fil d'Ariane (5,36:1 sur blanc, 4,80:1 sur canevas). Jamais sur une tuile pastel (4,04 à 4,45:1).
- **Texte sur encre** (`#cfcbe0`) : sur-titres et légendes de la carte sombre, fermeture du toast (8,97:1).
- **Canevas** (`#f6f2ea`) : le fond de page, avec ses halos (`radial-gradient` halo lilas `#efe4f3` en haut à droite, halo pêche `#f6e6d6` en haut à gauche).
- **Surface** (`#ffffff`) : cartes, champs, boutons secondaires. **Fond vide** (`#fbf9f4`) : état vide, en-tête et pied de tableau. **Survol liste** (`#f3f1fa`) : ligne active d'un menu.
- **Filet de champ** (`#8a879c`, 3,48:1) : contour des champs, de la piste et du pouce d'un interrupteur inactif (`#d9d6e4`).
- **Encre éditoriale** (`#2f4a33`) : titres serif des contenus éditoriaux.

### Anciens jetons
Ils restent dans `app.css` tant que des écrans les utilisent ; un nouveau code ne les écrit plus. En attendant, dans le front React, les crans de texte de `loam` (400 à 950) pointent déjà sur la famille encre : un écran React pas encore migré n'écrit plus de texte brun, et chaque couple reste au-dessus du niveau AA qu'il atteignait (le cran 400 garde sa luminance, les plus sombres perdent un peu de contraste mais restent loin au-dessus de 4,5:1). Les vues Rails et les e-mails gardent leur rampe brune. Les crans de surface (50 à 300) restent chauds, avec le canevas.

| Ancien | Devient |
|---|---|
| `plum`, `brand-600` | `prune` |
| `brand-800`, `plum-ink` | `encre-douce` |
| `brand-900` | `encre` |
| `canvas` (`#f7f5f2`) | `canevas` |
| `loam-*`, `gray-*`, `slate-*`, `stone-*` (texte) | `encre`, `encre-douce` ou `texte-discret` |
| `loam-900/15`, `/20` (filets de champ) | `filet-champ` |
| `success-*`, `green-*` | `ton-succes` sur `tuile-pousse` ; `vert-action` pour un geste |
| `danger-*`, `red-*` | `ton-erreur` sur `tuile-rose` ; `alerte` pour un contour, un compteur ou un message |
| `amber-*`, `humus-*` | `ton-attention` sur `tuile-ble` |
| `pole-design` (`#6d7a00`), `pole-academy`, `pole-nursery`, `pole-heroes` | le trio `pole-*-fort`, `-teinte`, `-texte` |
| `feuille-500` | `vert-action` |

`danger-600` (`#a8321f`) existe parce que trois boutons destructeurs et des champs en erreur l'utilisaient sans qu'il soit défini ; il disparaît avec leur migration vers `alerte`.

### Named Rules

**The Bud Rule.** La règle du bourgeon : il apparaît une fois par zone, sur l'action qui fait avancer. Deux bourgeons dans une carte, c'est deux actions principales : il en faut une.

**The Pole Trio Rule.** La règle du trio de pôle : une puce = teinte + texte. Un événement d'agenda = teinte pastel + barre d'accent gauche en couleur forte (`--contour`), carte arrondie sans bordure périphérique ; le texte prend la teinte lisible du trio. Une barre ou un point = fort. Sur Design Labs et Nursery, le texte n'est jamais en blanc. Artichaut (2,08:1) et mangue (2,24:1) ne portent jamais seuls une information : un libellé ou une valeur les accompagne.

**The No Red-Green Rule.** La règle du ni rouge ni vert : dans un graphique, jamais rouge contre vert. Recettes prune, dépenses miel, prévu brume ; chaque barre ou segment porte sa valeur écrite ou un contour encre de 1 px, car la légende seule n'aide pas à voir une barre à 1,7:1.

## Typography

**Police :** Lato partout dans l'application, en 400, 700 et 900 (auto-hébergée, `frontend/src/styles/fonts`). Les maquettes écrivent parfois 800 ; elles ne chargent pas cette graisse et l'affichent en 900 : on écrit 900.
**Police éditoriale :** EB Garamond (jeton `font-editorial` ; seule la graisse 500 est auto-hébergée, la 700 reste à ajouter), en encre éditoriale, réservée aux contenus éditoriaux (couvertures de Carnets, citations). Jamais d'italique sur le serif.

**Caractère :** des titres noirs et serrés qui donnent l'aplomb, un corps en 15 px très lisible, et la hiérarchie portée par la taille et la graisse 900 plutôt que par la couleur.

### Hierarchy
- **h1** (900, 44 px, interligne 1,08, approche -0,02em) : le titre de la page, un seul par écran. Sur téléphone, 18 px (interligne 1,1).
- **h2** (900, 19 px) : le titre d'une section de page (« Cette semaine »).
- **h3 carte** (900, 17 px) : le titre d'une carte, avec son compteur discret à droite (« Participants · 3 oui »).
- **Corps** (400, 15 px) : le texte courant d'un contenu. **Courant** (400, 14 px) : champs, tableaux, onglets, fil d'Ariane.
- **Secondaire** (400, 13 px, texte discret) : « Ajouté par Camille · il y a 2 h ».
- **Pastille** (700, 12 px) ; **sur-titre** (900, 11 px, +0,12em, majuscules, texte discret) : « NOUVEAU · PARU LE 24 NOVEMBRE ».
- **Chiffre** (900, 30 px, chiffres tabulaires) : les montants et durées des tuiles ; 28 px dans la carte sombre.
- **Bouton** (700, 13,5 px pour le principal, 13 px pour les autres) et **libellé de champ** (900, 12,5 px).

Majuscule au premier mot seulement. Jamais de tiret cadratin. « forêt comestible », jamais « forêt » seul.

## Layout

**Bureau.** La page est une colonne de 1180 px au plus (`max-w-page`, jeton `--container-page`), à 56 px du rail, 32 px du haut, avec 26 px entre les sections. Le rail est une pilule encre flottante de 56 px de large, rayon 28, à 16 px du bord, collante, avec son ombre (`0 18px 40px rgba(43,40,64,.35)`). En bas flotte **My Bar**, la barre personnelle (toi, Mes tâches, Agenda, Signets, Mes notes, Mes heures ; à droite l'événement qui arrive, le portefeuille en Semos (une pochette `terre` surpiquée, sa patte prune à bouton miel, un billet bourgeon qui monte au survol) et « Pour toi ») : pilule encre de 44 px, dépliée comme repliée (ses boutons montrent une pilule de 36 px mais se cliquent sur toute la hauteur), repliée par défaut. Elle se déplie comme une pousse : le bord file vers la droite sur un ressort, une lueur bourgeon à la pointe, chaque bouton surgit à son passage et de jeunes pousses sortent derrière elle puis se retirent ; elle se replie d'un coup sec en semant ses feuilles (`app/myBar/foldMotion.ts`). Seulement au clic, jamais au chargement, et rien ne bouge sous `prefers-reduced-motion`. La page réserve 110 px en bas pour elle, et `scroll-padding-bottom: 110px` empêche qu'un élément atteint au clavier passe dessous.

**En-tête de page.** Toute page l'écrit avec `PageHeader` (`frontend/src/ui`), dans une colonne `max-w-page` sans marge ni centrage à elle : le Shell pose déjà les marges. Jamais de bandeau illustré ni de titre en serif. Le h1 à gauche, la barre d'actions (`PageHeaderActions`) à droite ; elle passe sous le titre quand la place manque. Dans cette barre, **tous les boutons font 29 px**, la hauteur des boutons icône : secondaire, principal, création, visio, terminer. Ailleurs, **tous les boutons d'une même ligne font 38 px**. L'en-tête n'est pas collant.

**Filtres.** Les filtres d'une liste vivent sur la ligne des onglets (contrôle segmenté à gauche, recherche et menus à droite), jamais sur une ligne de champs pleine largeur.

**Téléphone (moins de 768 px, la PWA).** Le rail et My Bar laissent place à une barre d'onglets blanche en bas, filet encre à 8 % au-dessus : Accueil, Agenda, Tâches, Messagerie, Plus. Icône active sur un carré encre rayon 9, libellé encre ; les autres en texte discret ; compteurs `CountBadge` sur les icônes. Marges de page 12 px, h1 18 px avec la recherche et les notifications en boutons ronds à droite. La création se fait par un bouton flottant au-dessus de la barre : carré arrondi de 46 px, rayon 16, encre, « + » en bourgeon. Les tâches se cochent aussi en glissant vers la droite. Le panneau de Messagerie devient une feuille plein écran.

## Elevation & Depth

Presque plat. Une seule ombre pour les surfaces posées, l'ombre douce de carte (`0 1px 2px rgba(43,40,64,.05), 0 8px 24px rgba(43,40,64,.06)`). Les menus déroulants ont une ombre plus nette (`0 12px 30px rgba(43,40,64,.16)` plus un filet de 1 px à 8 %). Le toast a la plus forte (`0 12px 30px rgba(0,0,0,.2)`), seule ombre noire, parce qu'il flotte au-dessus de tout. My Bar flotte comme le rail : la pilule encre porte `--shadow-my-bar` (`0 14px 36px rgba(43,40,64,.32)`), ses panneaux (cartes blanches rayon 22, au-dessus de la barre) `--shadow-my-bar-panel` (`0 24px 60px rgba(43,40,64,.3)` plus un filet de 1 px à 6 %). Aucune carte n'a de bordure : c'est l'ombre et le contraste blanc sur crème qui la détachent.

## Shapes

Rayon 22 pour les cartes, les tuiles et la carte sombre ; 18 pour l'état vide ; 14 pour les menus et le toast ; 12 pour les champs et les tableaux ; 8 pour les boutons icône et le bouton de création ; pilule pour les boutons, les pastilles, les filtres, les contrôles segmentés et les avatars. Jamais d'avatar carré.

## Components

Chaque pièce porte le nom qu'elle a dans `frontend/src/ui`.

### États communs
- **Focus** : anneau de 2 px, décalé de 2 px (`focus-visible`). Prune sur fond clair ; bourgeon ou blanc sur fond encre (rail, My Bar, toast, carte sombre). Prune sur encre est interdit (2,11:1). Les champs prennent l'anneau prune collé, sans décalage.
- **Survol** : encre devient encre douce ; blanc devient canevas ; vert action devient vert action fort ; un lien prune devient encre.
- **Désactivé** : opacité 50 % et curseur interdit ; si le bouton doit rester atteignable au clavier pour expliquer pourquoi, `aria-disabled="true"` plutôt que `disabled`.
- **En cours** : le bouton garde sa taille, son libellé dit le geste en cours (« Envoi… ») et il passe en `aria-disabled` jusqu'à la réponse.

### Buttons
- **`Button variant="primary"`** : encre, texte blanc 700 13,5 px, 38 px, pilule, avec à droite la pastille bourgeon de 30 px qui porte la flèche. Un seul par zone. Dans la barre d'en-tête : 29 px, pastille de 23 px.
- **`Button variant="secondary"`** : blanc, filet encre à 14 %, texte encre 700 13 px, icône facultative à gauche.
- **`Button variant="danger"`** : blanc, contour de 2 px alerte, texte alerte 900 13 px. Pour clore ou supprimer ; confirmation si le geste est irréversible.
- **`IconButton`** : 29 px (au-dessus des 24 px de WCAG 2.5.8), rayon 8, blanc, filet, icône prune 13 px. Toujours un nom, affiché en infobulle au survol et au focus ; l'infobulle reste tant qu'on la survole et se ferme par Échap. Pas de zone de clic élargie, qui chevaucherait le bouton voisin.
- **`Button variant="create"`** : vert action, rayon 8, « + » devant le libellé. Le geste de création de l'en-tête.
- **`PageHeaderActions`** : la barre d'actions de l'en-tête ; tout bouton qui y entre prend la taille 29 px.
- **`TextLink`** : texte prune souligné, pour une action légère dans une carte (« + Demander un sujet »).

### Chips
**`Chip`** dit un état ou une catégorie, jamais une action : pilule, 12 px 700, lavande par défaut ; tons `success` (pousse et ton succès), `warning` (blé et ton attention), `danger` (rose et ton erreur). **`PoleChip`** prend le trio de son pôle. **`CountBadge`** : pastille alerte de 18 px, chiffre blanc 900, sur une icône de navigation ; le lecteur d'écran entend ce qu'il compte. **`Dot`** : point miel (`#e8b93a`) de 9 px, « quelque chose approche » ; anneau blanc sur fond encre, anneau encre de 1,5 px sur fond clair (le miel seul n'y fait que 1,8:1), toujours doublé d'un texte pour les lecteurs d'écran.

### Avatars
**`Avatar`** : initiales blanches 900 sur la couleur de la personne (jetons `avatar-1` à `avatar-7`, toujours 4,5:1 au moins sous le blanc), rond, tailles 22, 26 et 36, anneau blanc de 2 px ; `present` ajoute l'anneau vert action. **`AvatarStack`** : trois visages chevauchés puis « +N » sur encre ; le groupe se lit comme la liste des noms. **`OrganisationLogo`** : une organisation, jamais une personne ; son logo entier, jamais rogné, sur une tuile blanche arrondie (`tile`) ou en tête de carte (`banner`), ses initiales sur lavande quand il manque.

### Cards
- **`Card`** : blanche, rayon 22, ombre douce, sans bordure, sans liseré coloré, marge 20 × 22. Titre h3 900 17 px, compteur discret à droite.
- **`StatTile`** : tuile pastel (lavande, blé, rose, pousse, dans cet ordre), chiffre 900 30 px en encre, légende 12,5 px en encre douce.
- **`HighlightCard`** : carte encre, sur-titre et légende en texte sur encre, chiffre 900 28 px blanc. Une seule par écran.

### Inputs
- **`TextField`** : libellé 900 12,5 px au-dessus, toujours visible ; champ blanc 40 px (44 px sur téléphone, écart voulu : voir les Do), rayon 12, filet de champ. Au focus, anneau prune de 2 px (contour et outline de 1 px chacun). Texte indicatif en texte discret, jamais porteur d'une information nécessaire. En erreur, `aria-invalid`, contour alerte et message alerte sous le champ, relié par `aria-describedby`.
- **`SearchSelect`** : toute liste de données (projets, contacts, sessions) est un menu déroulant AVEC recherche, jamais un `<select>` natif. Motif combobox ARIA 1.2 : `role="combobox"`, `aria-expanded`, `aria-controls` vers un `listbox` d'`option`, `aria-activedescendant` ; clavier ↑ ↓ Entrée Échap ; « Aucun résultat » dit quand rien ne correspond. Loupe dans le champ, menu blanc rayon 14, ligne active sur survol liste en 700 avec une barre prune de 3 px à gauche (le fond seul ne se distingue qu'à 1,12:1).
- **`SearchInput`** : champ pilule avec loupe, pour filtrer une liste ; son nom se lit même sans libellé visible.
- **`Switch`** : 36 × 22, vert action quand il est actif ; inactif, piste `piste-switch` et pouce cerclés du filet de champ. Le libellé à côté fait partie de la cible.
- **`SegmentedControl`** : un choix exclusif de vue ; pilule blanche à filet, segment actif prune plein, texte blanc ; boutons à `aria-pressed`.
- **`FilterChips`** : filtres d'une liste ; pilules blanches à filet, la pastille active en encre pleine.
- Tout champ « description » est un éditeur riche, et tout éditeur riche joint des fichiers (trombone ou glisser-déposer). Enregistrement automatique quand c'est possible, sinon un seul bouton principal.

### Lists, tables and navigation
- **`DataTable`** : tableau blanc rayon 12, cadre de 1 px à 12 %, en-têtes en majuscules 12 px 700 interlettrés (.06em) en texte discret sur fond vide, lignes séparées d'un filet à 6 %, nombres alignés à droite en chiffres tabulaires, pied de total en 900 sur fond vide. Dans l'Administratif, façon Airtable (colonnes, édition en ligne, totaux, tiroir).
- **`Breadcrumb`** : 14 px, texte discret, liens prune soulignés séparés par « › ».
- **`Tabs`** : onglets 700 14 px en texte discret, l'actif en encre souligné de 2,5 px. Trop nombreux pour la largeur : fondu à droite et bouton rond « › ».
- **Rail** : pilule encre flottante, icônes, `CountBadge` et `Dot` sur les icônes, sélecteur de hubs, avatar de la personne en bas. Le filet qui ouvre un groupe porte un point de 4 px : au survol et au focus, le filet s'élargit, le point passe en bourgeon et l'infobulle dit à qui ce groupe est ouvert.

### Feedback
- **`Toast`** : encre, rayon 14, annoncé en `role="status"` sans prendre le focus. 5 s, ou 8 s avec « Annuler » (en bourgeon), en pause sous la souris ou le focus ; l'annulation reste possible ailleurs (corbeille, historique). Il ne recouvre jamais My Bar.
- **`UpdateNotice`** : « Une nouvelle version de My Semisto est en ligne », même surface que le toast (encre, rayon 14), en haut au centre pour ne pas croiser les toasts. Elle reste jusqu'au choix : « Recharger » (pilule bourgeon) ou « Plus tard », qui la cache jusqu'à la version suivante. Jamais de rechargement tout seul.
- **`EmptyState`** : fond vide, rayon 18, pastille lavande avec une icône, titre 900, une phrase sur le ton « Viens, on te montre » (« Pas encore de carnet. Et si tu écrivais le premier ? »), puis le bouton principal.
- **`Skeleton`** : barres arrondies en dégradé lavande très pâle pendant un chargement, jamais une page blanche. La zone porte `aria-busy="true"` et un `role="status"` caché dit « Chargement de … » ; les barres sont `aria-hidden`. Le dégradé ne s'anime pas sous `prefers-reduced-motion`.
- **`SideDrawer`** : le panneau latéral (`frontend/src/ui/Drawer.tsx`). Un `<dialog>` modal qui glisse de la droite sur grand écran (34 rem, `max-w-tiroir`, fond surface, ombre `shadow-tiroir`, voile encre à 30 %) et prend tout l'écran au téléphone. Il garde le focus en lui, se ferme par Échap, « Fermer » ou un clic sur le voile, et rend le focus à ce qui l'a ouvert (prop `retour` quand l'ouvreur n'est pas l'élément actif, par exemple après un clic souris sur Safari). Fiches de l'Administratif, Contacts, panneau d'un événement de l'Agenda.
- **`ConfirmationModal`** : tout geste qui ne se défait pas (supprimer) se confirme dans une modale, jamais par `window.confirm`. `<dialog>` modal natif, rayon carte, la question pour titre (`h2`, 900), ce qu'il faut choisir avant de confirmer (la portée d'une suppression dans une série), puis « Annuler » et le geste (`danger`). Le focus va à « Annuler » ; Échap ou « Annuler » ferment la modale seulement (jamais le tiroir qui la porte) et l'écran rend le focus au bouton qui l'a ouverte, comme après un échec.

### Agenda
Une seule famille de pièces pour les vues Jour, Semaine, Mois et Année : la couleur dit le pôle, les avatars disent qui vient.
- **`AgendaToolbar`** : la période à gauche, les vues (`SegmentedControl` Jour, Semaine, Mois, Année) puis la navigation (précédent, « Aujourd'hui », suivant) tout à droite.
- **`AgendaEvent`** : hauteur = durée, teinte pastel du pôle avec barre d'accent gauche en couleur forte, carte arrondie sans bordure ; même langage pour les blocs horaires et la bande journée entière / multi-jours. Avatars dès 68 px. `compact` : titre et heure (ou titre seul en journée entière). `ongoing` : anneau vert qui respire deux cycles de 2,4 s puis reste fixe, absent sous `prefers-reduced-motion`. `past` : on atténue la teinte et la barre, jamais le texte. `cancelled` : titre barré sur fond uni, hachures hors de la zone du titre ; reste visible, et le survol dit qui a annulé et pourquoi. `archived` (projet archivé) : atténué comme `past`, et le dit en toutes lettres (« Projet archivé », « · archivé » en `compact`).
- **`MonthGrid`** : une case par jour, événements en ligne, barres pour plusieurs jours, congés en bande terre.
- **`Timeline`** : une pièce, deux échelles. Par jour sur l'année (`YearTimeline`, couleur par pôle, libellé à côté des barres courtes) et par mois sur dix mois glissants (la frise Academy, couleur par hub, libellés tronqués) ; la barre d'aujourd'hui en `point-miel` cerclé d'encre de 1 px.

## Do's and Don'ts

### Do:
- **Do** construire un écran uniquement avec les pièces de `frontend/src/ui`, et commencer toute nouvelle feature par la liste des pièces qu'elle utilise.
- **Do** n'écrire que des jetons : aucune couleur, taille ou ombre en dur.
- **Do** garder un seul bouton principal (encre et bourgeon) par zone, et la même hauteur pour tous les boutons d'une ligne (38 px, ou 29 px dans l'en-tête).
- **Do** donner à chaque liste un état vide qui invite à agir, à chaque chargement un squelette, à chaque geste un toast.
- **Do** contourner les champs du filet de champ (3,48:1) : le filet à 16 % des maquettes ne se voit pas assez (1,36:1, WCAG 1.4.11). C'est un écart voulu aux maquettes, comme le texte indicatif en texte discret (les maquettes : `#9a97ad`, 2,84:1) et les libellés des onglets mobiles en texte discret (les maquettes : `#8a879c` en 9,5 px). Les autres écarts voulus, tous pour WCAG 2.2 AA : le toast avec « Annuler » reste jusqu'à sa fermeture (maquettes : 5 s) ; l'anneau `ongoing` respire deux cycles puis reste fixe (maquettes : sans fin) ; un événement `past` atténue sa teinte et pas son texte, un `cancelled` garde son titre sur fond uni (maquettes : opacité et hachures sur tout l'événement) ; le `Dot` est cerclé d'encre sur fond clair (maquettes : blanc) ; la ligne active de `SearchSelect` porte une barre prune (maquettes : fond seul) ; les barres de graphique portent leur valeur ou un contour encre ; les champs font 44 px sur téléphone (le seul champ mobile des maquettes, sur un formulaire public, fait 46 px) ; la barre d'aujourd'hui des frises est en `point-miel` cerclé d'encre (maquettes : `#f2a900` sans anneau, 1,9:1 sur blanc) ; un sur-titre vert posé sur le canevas (hors carte) passe en `vert-action-fort` (maquettes : `#3d7d42`, 4,47:1 sur le canevas, moins sous les halos) ; la date sous le titre de l'accueil est en `encre-douce` (maquettes : `#595959`, sous 4,5:1 sur les halos) ; l'étoile « ma journée » cochée est en `point-miel` cerclée d'encre et la non cochée garde la forme creuse ☆ en filet de champ (maquettes : ★ plein `#f2a900` et `#c9c2b5`, 1,8:1).
- **Do** doubler d'un libellé ou d'une valeur toute couleur de pôle forte ou de donnée.

### Don't:
- **Don't** utiliser un `<select>` natif pour choisir parmi des données : `SearchSelect`.
- **Don't** mettre de bordure ni de liseré coloré sur une carte.
- **Don't** faire de la prune la couleur de tous les boutons : le principal est en encre, la prune sert aux états actifs et aux liens.
- **Don't** écrire en blanc sur artichaut ou mangue, ni en texte discret sur une tuile pastel.
- **Don't** utiliser le serif hors des contenus éditoriaux, ni en italique.
- **Don't** inventer une pièce dans un écran : l'ajouter d'abord au guide et à `frontend/src/ui`.
- **Don't** utiliser les rampes brutes de Tailwind (`gray`, `slate`, `red`, `amber`…) ni les anciens jetons : la table « Anciens jetons » dit par quoi les remplacer.
