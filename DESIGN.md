---
name: My Semisto
description: L'atelier de la pépinière. Le système des maquettes v2, que le front React doit rejoindre.
colors:
  encre: "#2b2840"
  prune: "#5b5781"
  encre-douce: "#3c3956"
  texte-discret: "#6b6880"
  canevas: "#f6f2ea"
  surface: "#ffffff"
  bourgeon: "#dfe8b8"
  vert-action: "#3d7d42"
  vert-action-fort: "#264f2b"
  filet-champ: "#8a879c"
  alerte: "#b01a19"
  danger-600: "#a8321f"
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
  h2:
    fontFamily: Lato
    fontSize: 19px
    fontWeight: 900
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
  secondaire:
    fontFamily: Lato
    fontSize: 13px
    fontWeight: 400
  sur-titre:
    fontFamily: Lato
    fontSize: 11px
    fontWeight: 900
    letterSpacing: 0.12em
  chiffre:
    fontFamily: Lato
    fontSize: 30px
    fontWeight: 900
  bouton:
    fontFamily: Lato
    fontSize: 13.5px
    fontWeight: 700
  libelle:
    fontFamily: Lato
    fontSize: 12.5px
    fontWeight: 700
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
  entre-sections: 26px
  page-max: 1180px
components:
  button-primary:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    typography: "{typography.bouton}"
    rounded: "{rounded.pilule}"
    height: 38px
    padding: 0 4px 0 16px
  button-primary-pastille:
    backgroundColor: "{colors.bourgeon}"
    textColor: "{colors.encre}"
    rounded: "{rounded.pilule}"
    size: 30px
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.encre}"
    typography: "{typography.bouton}"
    rounded: "{rounded.pilule}"
    height: 38px
    padding: 0 13px
  button-danger:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.alerte}"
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
    rounded: "{rounded.icone}"
    height: 29px
    padding: 0 12px
  chip:
    backgroundColor: "{colors.tuile-lavande}"
    textColor: "{colors.encre-douce}"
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
    rounded: "{rounded.carte}"
    padding: 18px
  text-field:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.encre}"
    rounded: "{rounded.champ}"
    height: 40px
    padding: 0 12px
  search-select-menu:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.menu}"
    padding: 6px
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
  toast:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    rounded: "{rounded.menu}"
    padding: 12px 16px
  empty-state:
    backgroundColor: "#fbf9f4"
    rounded: "{rounded.vide}"
    padding: 22px
---

# Design System: My Semisto

## 1. Overview

**Creative North Star : « L'atelier de la pépinière »**

My Semisto est l'endroit où l'équipe de Semisto fait pousser ses projets de forêt comestible, ses formations et sa vie associative. L'interface ressemble à un atelier rangé un matin de printemps : un fond crème chaud, des cartes blanches posées sans bordure, de l'encre profonde pour ce qui compte, et une seule touche de vert tendre (le bourgeon) pour dire « c'est par ici ». Accueillant, vivant, simple.

Ce document décrit le système des **maquettes v2** (le canevas « My Semisto v2 : maquettes », écran `StyleGuide`), qui fait foi. Le front React actuel s'en est écarté : chaque écran a recomposé ses boutons, ses champs et ses cartes en classes Tailwind. La règle est donc celle du guide de style des maquettes : **un écran se construit uniquement avec les pièces décrites ici**. Une pièce manque ? On l'ajoute d'abord ici et dans `frontend/src/ui`, avec son nom et sa règle, puis on l'utilise. Le guide vit dans le code à `/app/styleguide`, rendu par les vrais composants React, pour qu'il ne vieillisse pas.

Ce que le système refuse : l'outil comptable austère, le jargon, le formulaire brut (select natif, champ sans libellé, page blanche pendant un chargement), et l'interface générique « admin Tailwind » où tout est prune, tout est pilule de 44 px, tout est carte à filet gris.

**Caractéristiques clés :**
- Titres en Lato 900, grands et serrés ; le reste en Lato 400 et 700.
- Encre `#2b2840` pour l'action principale, avec sa pastille flèche bourgeon.
- Cartes blanches rayon 22, ombre douce, jamais de bordure ni de liseré coloré.
- Tuiles pastel pour les chiffres clés, une carte sombre pour le point fort de l'écran.
- Fond de page crème avec deux halos très doux (lilas et pêche).
- Chaque geste a une réponse visible (toast), chaque liste a un état vide qui invite à agir.

## 2. Colors

Une couleur sert toujours le même rôle. Aucune autre valeur dans le code : uniquement ces jetons (`frontend/src/styles/app.css`, bloc « Maquettes v2 »).

### Primary
- **Encre** (`#2b2840`) : titres, texte fort, bouton principal, carte sombre, toast, pastille de filtre active.
- **Prune** (`#5b5781`) : la couleur de la marque ; onglet actif d'un contrôle segmenté, icône d'un bouton icône, liens, anneau de focus.
- **Bourgeon** (`#dfe8b8`) : l'accent unique. La pastille flèche du bouton principal, le lien « Annuler » d'un toast, l'anneau de l'avatar de la personne connectée. Jamais en fond de surface.

### Secondary
- **Vert action** (`#3d7d42`, survol `#264f2b`) : les gestes de création et de connexion de l'en-tête (« + Nouvelle tâche », « Rejoindre la visio »), l'interrupteur activé, l'anneau de présence. Jamais deux verts dans une même zone.
- **Tuiles pastel, dans cet ordre** : Lavande `#e6e3f3` (1), Blé `#fbe9b7` (2, attention), Rose `#f6d9d6` (3, erreur), Pousse `#e2ebc9` (4, succès). Terre `#efe2cf` pour les congés et les saisons.
- **Pôles** : chaque pôle a un trio (fort, teinte, texte), le même partout. Design Labs artichaut `#afbd00`, Academy grenade `#b01a19`, Nursery mangue `#ef9b0d`, Food Forest Heroes myrtille `#234766`, Vie associative prune `#5b5781`.
- **Données** : recettes prune `#5b5781`, dépenses miel `#e3b44f`, prévu brume `#c9c6d6`.

### Neutral
- **Encre douce** (`#3c3956`) : texte des pastilles neutres, survol des boutons icône.
- **Texte discret** (`#6b6880`) : métadonnées, descriptions, en-têtes de tableau, texte indicatif des champs (5,36:1 sur blanc, 4,80:1 sur canevas).
- **Canevas** (`#f6f2ea`) : le fond de page, avec ses halos (`radial-gradient` lilas `#efe4f3` en haut à droite, pêche `#f6e6d6` en haut à gauche).
- **Surface** (`#ffffff`) : cartes, champs, boutons secondaires.
- **Filet de champ** (`#8a879c`, 3,48:1) : le contour des champs de saisie.

### Named Rules

**The Bud Rule.** Le bourgeon apparaît une fois par zone, sur l'action qui fait avancer. Deux bourgeons dans une carte, c'est deux actions principales : il en faut une.

**The Pole Trio Rule.** Une puce de pôle = teinte + texte. Un événement d'agenda = teinte + contour fin de la couleur forte, jamais de liseré d'un seul côté. Une barre ou un point = fort. Sur Design Labs et Nursery, le texte est en encre, jamais en blanc. Artichaut (2,08:1) et mangue (2,24:1) ne portent jamais seuls une information : un libellé ou une valeur les accompagne.

**The No Red-Green Rule.** Dans un graphique, jamais rouge contre vert : recettes prune, dépenses miel, prévu brume, toujours avec une légende ou une valeur écrite.

## 3. Typography

**Police :** Lato partout dans l'application, en 400, 700 et 900 (auto-hébergée, `frontend/src/styles/fonts`).
**Police éditoriale :** EB Garamond 700, réservée aux contenus éditoriaux (couvertures de Carnets, citations). Jamais d'italique sur le serif.

**Caractère :** des titres noirs et serrés qui donnent l'aplomb, un corps en 15 px très lisible, et la hiérarchie portée par la taille et la graisse 900 plutôt que par la couleur.

### Hierarchy
- **h1** (900, 44 px, interligne 1,08, approche -0,02em) : le titre de la page, un seul par écran.
- **h2** (900, 19 px) : le titre d'une section de page (« Cette semaine »).
- **h3 carte** (900, 17 px) : le titre d'une carte, avec son compteur discret à droite (« Participants · 3 oui »).
- **Corps** (400, 15 px) : le texte courant.
- **Secondaire** (400, 13 px, texte discret) : « Ajouté par Camille · il y a 2 h ».
- **Sur-titre** (900, 11 px, +0,12em, majuscules, texte discret) : « NOUVEAU · PARU LE 24 NOVEMBRE ».
- **Chiffre** (900, 30 px, chiffres tabulaires) : les montants et durées des tuiles.
- **Bouton** (700, 13,5 px) et **libellé de champ** (700, 12,5 px).

Majuscule au premier mot seulement. Jamais de tiret cadratin. « forêt comestible », jamais « forêt » seul.

## 4. Layout

La page est une colonne de 1180 px au plus, à 56 px du rail, 32 px du haut, avec 26 px entre les sections. Le rail sombre est fixe à gauche ; la barre personnelle (le dock) flotte en bas, pilule encre, et la page réserve 110 px en bas pour elle.

L'en-tête de page aligne le h1 à gauche et la barre d'actions à droite. Dans cette barre, **tous les boutons font 29 px**, la hauteur des boutons icône : secondaire, principal, création, visio, terminer. Ailleurs, **tous les boutons d'une même ligne font 38 px**.

Les filtres d'une liste vivent sur la ligne des onglets (contrôle segmenté à gauche, recherche et menus à droite), jamais sur une ligne de champs pleine largeur.

## 5. Elevation & Depth

Presque plat. Une seule ombre pour les surfaces posées, l'ombre douce de carte (`0 1px 2px rgba(43,40,64,.05), 0 8px 24px rgba(43,40,64,.06)`). Les menus déroulants ont une ombre plus nette (`0 12px 30px rgba(43,40,64,.16)` plus un filet de 1 px à 8 %), le toast l'ombre la plus forte. Aucune carte n'a de bordure : c'est l'ombre et le contraste blanc sur crème qui la détachent.

## 6. Shapes

Rayon 22 pour les cartes, les tuiles et la carte sombre ; 18 pour l'état vide ; 14 pour les menus et le toast ; 12 pour les champs ; 8 pour les boutons icône et le bouton de création ; pilule pour les boutons, les pastilles, les filtres, les contrôles segmentés et les avatars. Jamais d'avatar carré.

## 7. Components

Chaque pièce porte le nom qu'elle aura dans `frontend/src/ui`.

### Buttons
- **`Button variant="primary"`** : encre, texte blanc 700, 38 px, pilule, avec à droite la pastille bourgeon de 30 px qui porte la flèche. Un seul par zone. Dans la barre d'en-tête : 29 px, pastille de 23 px.
- **`Button variant="secondary"`** : blanc, filet encre à 14 %, texte encre 700, icône facultative à gauche.
- **`Button variant="danger"`** : blanc, contour de 2 px grenade `#b01a19`, texte grenade. Pour clore ou supprimer ; confirmation si le geste est irréversible.
- **`IconButton`** : 29 px, rayon 8, blanc, filet, icône prune 13 px. Toujours une infobulle (son `aria-label` s'affiche au survol et au focus). Zone de clic portée à 44 × 44 px par une marge invisible.
- **`Button variant="create"`** : vert action, rayon 8, 29 px, « + » devant le libellé. Le geste de création de l'en-tête.
- **`Link`** : texte prune souligné, pour une action légère dans une carte (« + Demander un sujet »).

### Chips
**`Chip`** dit un état ou une catégorie, jamais une action : pilule, 12 px 700, lavande par défaut ; tons `success` (pousse), `warning` (blé), `danger` (rose). **`PoleChip`** prend le trio de son pôle. **`CountBadge`** : pastille grenade de 18 px, chiffre blanc 900, sur une icône de navigation. **`Dot`** : point miel de 9 px, « quelque chose approche », toujours doublé d'un texte pour les lecteurs d'écran.

### Avatars
**`Avatar`** : initiales blanches 800 sur la couleur de la personne, rond, tailles 22, 26 et 36, anneau blanc de 2 px ; `ring="present"` ajoute l'anneau vert action. **`AvatarStack`** : trois visages chevauchés puis « +N » sur encre.

### Cards
- **`Card`** : blanche, rayon 22, ombre douce, sans bordure, sans liseré coloré, marge 20 × 22. Titre h3 900 17 px, compteur discret à droite.
- **`StatTile`** : tuile pastel (lavande, blé, rose, pousse, dans cet ordre), chiffre 900 30 px, légende 12,5 px.
- **`HighlightCard`** : carte encre, sur-titre lilas pâle `#cfcbe0`, chiffre 900 28 px blanc. Une seule par écran.

### Inputs
- **`TextField`** : libellé 700 12,5 px au-dessus, toujours visible ; champ blanc 40 px, rayon 12, filet de champ. Au focus, anneau prune de 2 px. En erreur, `aria-invalid` et contour `danger-600`, avec le message sous le champ.
- **`SearchSelect`** : toute liste de données (projets, contacts, sessions) est un menu déroulant AVEC recherche, jamais un `<select>` natif. Loupe dans le champ, menu blanc rayon 14, ligne active sur `#f3f1fa` en 700.
- **`SearchInput`** : champ pilule avec loupe, pour filtrer une liste.
- **`Switch`** : 36 × 22, vert action quand il est actif ; inactif, piste `#d9d6e4` avec un filet de champ.
- **`SegmentedControl`** : un choix exclusif de vue ; pilule blanche à filet, segment actif prune plein, texte blanc.
- **`FilterChips`** : filtres d'une liste ; pilules blanches à filet, la pastille active en encre pleine.
- Tout champ « description » est un éditeur riche, et tout éditeur riche joint des fichiers (trombone ou glisser-déposer). Enregistrement automatique quand c'est possible, sinon un seul bouton principal.

### Lists, tables and navigation
- **`DataTable`** : tableau blanc rayon 12, en-têtes 11,5 px 800 texte discret, lignes séparées d'un filet à 6 %, nombres alignés à droite en chiffres tabulaires, total en 900. Dans l'Administratif, façon Airtable (colonnes, édition en ligne, totaux, tiroir).
- **`Breadcrumb`** : 14 px, `#595959`, lien souligné puis « › ».
- **`Tabs`** : onglets 700 14 px texte discret, l'actif en encre souligné de 2,5 px.
- **Rail** : colonne encre à gauche, icônes, `CountBadge` et `Dot` sur les icônes, sélecteur de hubs, avatar de la personne en bas.

### Feedback
- **`Toast`** : encre, rayon 14, 5 s, avec « Annuler » en bourgeon quand c'est possible.
- **`EmptyState`** : fond `#fbf9f4` rayon 18, pastille lavande avec une icône, titre 800, une phrase sur le ton « Viens, on te montre » (« Pas encore de carnet. Et si tu écrivais le premier ? »), puis le bouton principal.
- **`Skeleton`** : barres arrondies en dégradé lavande très pâle pendant un chargement, jamais une page blanche.

### Agenda
Une seule famille de pièces pour les vues Jour, Semaine, Mois et Année : la couleur dit le pôle, les avatars disent qui vient. **`AgendaEvent`** : hauteur = durée, teinte du pôle avec contour fin fort, avatars dès 68 px ; `compact` (titre et heure), `ongoing` (anneau vert qui respire en 2,4 s, coupé si l'utilisateur réduit les animations), `past` (atténué), `cancelled` (hachuré, titre barré, reste visible). **`MonthGrid`**, **`YearTimeline`** et **`AcademyTimeline`** partagent la même logique de barres colorées.

## 8. Do's and Don'ts

### Do:
- **Do** construire un écran uniquement avec les pièces de `frontend/src/ui`, et commencer toute nouvelle feature par la liste des pièces qu'elle utilise.
- **Do** n'écrire que des jetons : aucune couleur, taille ou ombre en dur.
- **Do** garder un seul bouton principal (encre et bourgeon) par zone, et la même hauteur pour tous les boutons d'une ligne (38 px, ou 29 px dans l'en-tête).
- **Do** donner à chaque liste un état vide qui invite à agir, à chaque chargement un squelette, à chaque geste un toast.
- **Do** contourner les champs du filet de champ (3,48:1) : le filet à 16 % des maquettes ne se voit pas assez (1,36:1, WCAG 1.4.11).
- **Do** doubler d'un libellé ou d'une valeur toute couleur de pôle forte ou de donnée.

### Don't:
- **Don't** utiliser un `<select>` natif pour choisir parmi des données : `SearchSelect`.
- **Don't** mettre de bordure ni de liseré coloré sur une carte.
- **Don't** faire de la prune la couleur de tous les boutons : le principal est en encre, la prune sert aux états actifs et aux liens.
- **Don't** écrire en blanc sur artichaut ou mangue.
- **Don't** utiliser le serif hors des contenus éditoriaux, ni en italique.
- **Don't** inventer une pièce dans un écran : l'ajouter d'abord au guide et à `frontend/src/ui`.
- **Don't** utiliser les rampes brutes de Tailwind (`gray`, `slate`, `red`, `amber`…) : les tons `success`, `warning`, `danger` existent pour ça.
