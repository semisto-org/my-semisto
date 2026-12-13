---
name: My Semisto
description: L'outil de travail de Semisto, chaud et simple, dans le système Humus & Prune.
colors:
  prune: "#5b5781"
  prune-sombre: "#4a4668"
  prune-voile: "#f4f3f8"
  encre: "#2b2840"
  canevas: "#f6f2ea"
  surface: "#ffffff"
  loam-texte: "#1b1712"
  loam-doux: "#554c3f"
  loam-filet: "#dbd3c9"
  loam-fond: "#f7f5f2"
  feuille: "#3d7d42"
  humus: "#b8851a"
  succes: "#1e9459"
  danger: "#c03c28"
  danger-fort: "#a8321f"
  danger-fond: "#fdf2f0"
  danger-texte: "#7a2518"
  pole-design: "#afbd00"
  pole-academy: "#b01a19"
  pole-nursery: "#ef9b0d"
  pole-heroes: "#234766"
  pole-asso: "#5b5781"
  data-recettes: "#5b5781"
  data-depenses: "#e3b44f"
  data-prevu: "#c9c6d6"
typography:
  display:
    fontFamily: "Lato, ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "clamp(2rem, 6vw, 2.9rem)"
    fontWeight: 900
    lineHeight: 1.25
  headline:
    fontFamily: "Lato, ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "1.5rem"
    fontWeight: 900
    lineHeight: 1.33
  title:
    fontFamily: "Lato, ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "1.125rem"
    fontWeight: 700
    lineHeight: 1.55
  body:
    fontFamily: "Lato, ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.5
  body-sm:
    fontFamily: "Lato, ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 400
    lineHeight: 1.43
  label:
    fontFamily: "Lato, ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif"
    fontSize: "0.75rem"
    fontWeight: 700
    lineHeight: 1.33
rounded:
  sm: "4px"
  md: "6px"
  lg: "10px"
  xl: "14px"
  2xl: "20px"
  pill: "9999px"
spacing:
  champ-hauteur: "44px"
  bouton-px: "16px"
  carte-p: "20px"
  carte-p-large: "28px"
components:
  button-primary:
    backgroundColor: "{colors.prune}"
    textColor: "{colors.surface}"
    typography: "{typography.body}"
    rounded: "{rounded.pill}"
    padding: "0 16px"
    height: "44px"
  button-primary-hover:
    backgroundColor: "{colors.prune-sombre}"
  button-ghost:
    backgroundColor: "transparent"
    textColor: "{colors.loam-texte}"
    rounded: "{rounded.pill}"
    padding: "0 16px"
    height: "44px"
  button-ghost-hover:
    backgroundColor: "{colors.loam-fond}"
  input:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.loam-texte}"
    typography: "{typography.body}"
    rounded: "{rounded.lg}"
    padding: "0 12px"
    height: "44px"
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.2xl}"
    padding: "20px"
  alert-danger:
    backgroundColor: "{colors.danger-fond}"
    textColor: "{colors.danger-texte}"
    rounded: "{rounded.xl}"
    padding: "12px 16px"
  nav-rail:
    backgroundColor: "{colors.encre}"
    textColor: "{colors.surface}"
    rounded: "28px"
    width: "56px"
---

# Design System: My Semisto

## Overview

**Creative North Star: « L'atelier de la pépinière »**

My Semisto est un lieu de travail, pas une vitrine. On y entre le matin comme on entre dans l'atelier d'une pépinière : tout est rangé, les outils sont à portée de main, les matières sont chaudes, et rien ne crie pour attirer l'attention. Le canevas crème tient lieu de plan de travail, les cartes blanches sont les plateaux posés dessus, et la prune signe ce qu'on peut prendre en main : une action, un lien, l'endroit où l'on se trouve.

L'humeur est accueillante, vivante et simple. Accueillante parce que l'équipe y passe ses journées et que l'outil doit lui ressembler. Vivante parce que les pôles apportent chacun leur couleur, à petite dose, comme les étiquettes d'un rayon. Simple parce qu'une seule famille de caractères, une seule couleur d'action et une seule forme de bouton suffisent à tout dire.

Ce qu'on refuse : l'outil comptable austère, le jargon, et les formulaires bruts posés sans soin.

**Key Characteristics:**
- Un canevas crème chaud, des surfaces blanches, une encre prune très sombre.
- Une seule famille, Lato, en 400 et 700 ; la hiérarchie vient de la taille et de la couleur.
- Une seule couleur d'action, la prune.
- Des formes douces : boutons pilule, cartes très arrondies.
- Des cibles de 44 px partout, souris comme doigt.
- Presque plat : la profondeur vient du ton, l'ombre forte est réservée à ce qui flotte.

## Colors

Une palette de terre chaude où une seule couleur froide, la prune, porte l'action et l'identité.

### Primary
- **Prune** (#5b5781) : la couleur d'action et de marque. Boutons principaux, liens, titres de page, focus, indicateur de navigation. Sa rampe complète (`brand-50` à `brand-950`) sert aux voiles et aux survols.
- **Prune sombre** (#4a4668) : le survol du bouton principal.
- **Voile de prune** (#f4f3f8) : les fonds de puce et de bouton de fichier.

### Secondary
- **Feuille** (#3d7d42) : le vert de la réussite douce et du pôle design dans les anciennes vues.
- **Humus** (#b8851a) : l'ambre des avertissements et des mises en garde.
- **Pôles** : chaque pôle a un trio (fort, teinte, texte) défini dans les jetons. Design (artichaut #afbd00), Academy (#b01a19), Pépinière (mangue #ef9b0d), Heroes (#234766), Association (prune #5b5781).

### Neutral
- **Canevas** (#f6f2ea) : le fond de toute l'application.
- **Encre** (#2b2840) : le texte courant et le fond du rail de navigation.
- **Surface** (#ffffff) : cartes, champs, panneaux.
- **Loam** (#1b1712 à #f7f5f2) : la rampe neutre chaude qui remplace le gris. Texte fort (`loam-900`), texte secondaire (`loam-500` à `loam-700`), filets (`loam-200`, `loam-900` à 15 ou 20 % d'opacité), fonds discrets (`loam-50`).
- **Danger** (#c03c28, fond #fdf2f0, texte #7a2518) : les erreurs et les gestes destructeurs. Le cran `danger-600` (#a8321f) borde les champs en erreur et colore les boutons destructeurs pleins.

### Named Rules
**The One Action Rule.** La prune est la seule couleur d'action. Un bouton coloré d'une autre teinte n'est pas un bouton principal ; le danger ne colore que les gestes destructeurs.

**The Pole Trio Rule.** Une couleur de pôle n'apparaît jamais seule : une puce prend la teinte et le texte du trio, une barre ou un point prend la couleur forte. Sur artichaut et mangue, le texte est toujours foncé.

**The No Red-Green Rule.** Dans les données, jamais rouge contre vert : recettes en prune (#5b5781), dépenses en ambre (#e3b44f), prévu en lilas pâle (#c9c6d6).

## Typography

**Body Font:** Lato (repli : ui-sans-serif, system-ui, -apple-system, Segoe UI, sans-serif), auto-hébergée sous licence OFL. Une seule famille depuis 2026-10-05 : humaniste et ronde, elle reste lisible en petite taille et chaleureuse en grande.

Seules les graisses 400 et 700 sont chargées. Les titres déclarés en graisse 900 (`font-black`) s'affichent donc en 700 ; la différence entre un titre de page et un titre de section vient de la taille et de la couleur, pas de la graisse.

### Hierarchy
- **Display** (900 affiché en 700, clamp(2rem, 6vw, 2.9rem), prune) : le titre de page, une fois par écran.
- **Headline** (900 affiché en 700, 1.5rem, prune) : le titre d'un écran secondaire ou d'un panneau.
- **Title** (700, 1.125rem, loam-900) : les titres de section et de carte.
- **Body** (400, 15px) : le texte des champs, des boutons et de la lecture.
- **Body small** (400, 0.875rem) : le texte courant des listes et des fiches, de loin la taille la plus utilisée.
- **Label** (700, 0.75rem) : compteurs, puces, métadonnées.

**The Size Not Weight Rule.** Quand deux niveaux de titre se suivent, on les distingue par la taille et la couleur ; ajouter de la graisse ne change rien à l'écran.

## Layout

Le contenu vit dans une colonne fluide à droite d'un rail fixe. Sur ordinateur (à partir de 48rem), le rail de navigation flotte à gauche (56 px de large, à 16 px des bords) et le contenu commence à 112 px ; à droite, un panneau latéral peut s'ouvrir et réserver 28.5rem. Sous 48rem, le rail devient une barre flottante en bas de l'écran, et le contenu réserve 6rem plus la zone de sécurité pour ne jamais passer dessous.

Les largeurs de lecture sont bornées : `max-w-3xl` et `max-w-2xl` pour les formulaires et les fiches, 860 px pour les colonnes de lecture, 1280 px pour les écrans en tableau. Le rythme d'espacement est celui de Tailwind (pas de 4 px) : 12 px entre éléments d'une ligne, 20 px de marge intérieure de carte, 28 px à partir de `sm` pour les grandes cartes.

**The 44 Pixel Rule.** Tout ce qui se touche ou se clique fait au moins 44 px de haut (`min-h-11`) : boutons, champs, liens d'action, entrées de navigation.

## Elevation & Depth

Presque plat. La profondeur vient d'abord du ton : des surfaces blanches posées sur le canevas crème, des fonds `loam-50` pour les zones secondaires, des filets loam très légers. L'ombre douce teintée loam distingue une carte de son fond ; l'ombre forte est réservée à ce qui flotte au-dessus de la page.

**Shadow Vocabulary:**
- **sm** (`0 1px 3px` loam 8 %, `0 1px 2px` loam 5 %) : la carte ordinaire, de loin l'ombre la plus utilisée.
- **card** (`0 1px 2px` loam 4 %, `0 4px 16px` loam 6 %) : la carte mise en avant.
- **card-hover** (`0 2px 6px` loam 6 %, `0 12px 32px` loam 9 %) : le survol d'une carte cliquable.
- **panel** (`0 4px 24px` loam 10 %, `0 1px 4px` loam 6 %) : les panneaux latéraux.
- **modal** (`0 20px 60px` loam 18 %, `0 4px 16px` loam 8 %) : les fenêtres modales.
- **focus** (anneau de 3 px, prune 22 %) : le focus d'un champ.

**The Float Only Rule.** Une ombre forte signale que l'élément flotte au-dessus de la page (menu, panneau, modale). Une carte posée dans le flux ne prend que l'ombre douce, ou aucune.

## Shapes

Des formes douces et franches. Les boutons sont des pilules (9999px). Les cartes sont très arrondies (20px, parfois 22px sur les écrans récents). Les champs prennent un arrondi moyen (10px, ou 14px dans les formulaires récents). Le rail de navigation est une gélule de 28px, sa version mobile une barre de 20px. Les filets sont fins (1 px) et chauds : `loam-200` à 70 % sur les cartes, `loam-900` à 15 ou 20 % sur les champs.

## Components

### Buttons
Des pilules franches, toujours à 44 px de haut.
- **Principal** : fond prune, texte blanc, graisse 700, 15px, 16 px de marge latérale ; survol en prune sombre.
- **Discret** : sans fond, texte loam, survol en `loam-50` ou `loam-900` à faible opacité.
- **Lien d'action** : texte gras souligné, 44 px de haut, pour les gestes secondaires dans une phrase.
- **États** : focus par contour de 2 px prune (`focus-visible`), désactivé par `aria-disabled` à 60 % d'opacité, jamais par la seule couleur.

### Inputs
Surface blanche, 44 px de haut, 12 px de marge latérale, texte 15px `loam-900`, filet `loam-900` à 15 ou 20 %, arrondi de 10 ou 14 px. Le focus pose un contour de 2 px prune. Un champ en erreur est marqué par `aria-invalid`, prend une bordure `danger-600` (#a8321f) et renvoie au message d'erreur. L'étiquette est en 700, 0.875rem, `loam-800`.

### Cards
Le plateau posé sur le plan de travail : surface blanche, arrondi de 20px, filet `loam-200` à 70 %, ombre douce, 20 px de marge (28 px à partir de `sm`). Les zones de rangement à l'intérieur d'une carte prennent un fond `loam-50` et un arrondi de 14px, sans ombre.

### Alerts
Le message d'erreur est un bloc arrondi de 14px, fond `danger-50`, texte gras `danger-700`, 12 px sur 16 px de marge. Il reçoit le focus quand il apparaît.

### Navigation
**Le rail encre.** Une gélule encre (#2b2840) de 56 px de large, flottante à gauche, avec les icônes des espaces de travail en blanc et l'entrée active marquée. Sous 48rem, la même encre forme une barre flottante en bas, et le surplus s'ouvre dans un tiroir encre au-dessus d'elle. Un lien d'évitement « aller au contenu » apparaît au premier focus clavier.

### Chips
**La puce de pôle** : fond teinte et texte du trio du pôle, arrondi pilule, graisse 700, 0.75rem.

## Do's and Don'ts

### Do:
- **Do** prendre les couleurs dans les jetons de `frontend/src/styles/app.css` (Humus & Prune), jamais une valeur en dur.
- **Do** donner 44 px de haut (`min-h-11`) à tout élément interactif.
- **Do** marquer le focus par un contour de 2 px prune (`focus-visible:outline-2 focus-visible:outline-brand-600`).
- **Do** poser les cartes blanches sur le canevas (#f6f2ea), avec l'ombre douce `sm`.
- **Do** utiliser le trio d'un pôle (fort, teinte, texte) d'un seul tenant.
- **Do** écrire les libellés en français, sans tiret cadratin.

### Don't:
- **Don't** introduire une seconde famille de caractères : Lato seule, depuis 2026-10-05.
- **Don't** colorer un bouton principal autrement qu'en prune.
- **Don't** opposer rouge et vert dans un graphique.
- **Don't** utiliser le gris froid de Tailwind (`gray`, `slate`, `stone`) : le neutre est loam.
- **Don't** mettre une ombre forte (`lg`, `xl`, `panel`, `modal`) sur un élément posé dans le flux.
- **Don't** laisser un formulaire brut, sans les champs et boutons décrits ici.
