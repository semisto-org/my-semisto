# Direction design de Terranova — l'école 37signals

> **Historique, ne fait plus foi pour la v2 (2026-12-13).** La lignée « Basecamp 5 pour Semisto » n'est plus la position produit de My Semisto v2 : la position est désormais le modèle Semisto clonable par hub ([`PRODUCT.md`](../PRODUCT.md)). La règle de décision écran par écran qui remplace les douze principes ci-dessous n'est pas encore écrite ; c'est une décision ouverte de `PRODUCT.md`. Les règles concrètes de ce document (formulaires, mesures) restent la trace de l'interface v1 Hotwire, que le code v1 cite encore. Le statut « prescriptif » et la « lignée » qui suivent datent de la v1.

> **Statut** : manifeste de direction (parti pris de la Direction Artistique). Ce document
> énonce les principes de design que **nous imposons** à Terranova, puis audite chaque écran
> face au standard Basecamp 5. Il est prescriptif, pas descriptif : c'est la barre.
>
> **Lignée** : Terranova est « Basecamp 5 pour Semisto ». On hérite donc de la philosophie
> de design de 37signals (Getting Real, Shape Up, HEY) et du modèle UX Hotwire (Turbo +
> Stimulus). Ce fichier est la traduction de cette lignée dans notre langage visuel maison,
> « Humus & Prune ».

---

## Partie I — Les principes que nous imposons

Douze convictions. Chacune est une règle de décision : quand un choix de design se présente,
on tranche par ces principes, dans cet ordre.

### 1. Moins de logiciel, pas plus
La réponse par défaut à la complexité est la **soustraction**. Chaque élément d'interface est
une dette : à dessiner, tester, maintenir, expliquer — pour toujours. Sur chaque écran on se
demande d'abord *ce qu'on peut retirer*. La densité n'est pas de la richesse, c'est de la dette.
> *« The best way to reduce complexity is to eliminate it. »* — 37signals, *Getting Real*
> · <https://books.37signals.com/8/getting-real/126/less-software>

### 2. Design par l'épicentre
On construit du **cœur vers l'extérieur**. Sur chaque page : « quelle est la seule chose dont
cette page a besoin avant tout le reste ? » On dessine ça d'abord ; la navigation, le chrome,
les options viennent en dernier. Quand l'épicentre fonctionne, 80 % de la valeur est déjà là.
> *« What's the one thing it needs first before it needs anything else? What's the core? »*
> — 37signals, *Epicenter Design*
> · <https://signalvnoise.com/archives2/epicenter_software_design_building_features_from_the_inside_out>

### 3. Logiciel avec une opinion
On **décide les détails** pour que l'utilisateur n'ait pas à le faire. Chaque « rendons-le
configurable » est une décision qu'on refile à l'utilisateur. Terranova a des défauts
intelligents — un projet neuf arrive avec les bons outils cochés, la bonne couleur de pôle,
la bonne salutation. On assume nos choix.
> · <https://businessofsoftware.org/2020/07/jason-fried-talks-basecamp-strategy-design-hey/>

### 4. On optimise le chemin commun, pas le cas limite
On dessine pour **ce que la plupart des gens font la plupart du temps**. Le cas limite est géré
avec grâce, jamais au premier plan. La home montre les projets actifs et l'activité du jour —
pas les archives, pas les réglages, pas les templates rares (repoussés en bas).

### 5. Le design, c'est comment ça marche
Chez 37signals, le design « n'est pas tant rendre les choses jolies que déterminer ce qu'elles
devraient être et comment elles devraient fonctionner ». **L'interaction et la clarté précèdent
la décoration.** Une bordure ou une ombre de plus ne « fait » pas un design.
> · <https://industrialbrand.com/getting-real-37signals>

### 6. La hiérarchie vient du type et de l'espace
Corollaire visuel du principe 5 : on structure une page par la **typographie** (taille, graisse,
serif/sans) et par le **blanc**, pas par des filets et des cartes qui se chevauchent. Notre
signature : titre sans-serif plum pour l'identité, EB Garamond italique pour le registre chaud,
petites capitales espacées pour les intitulés de section, filet fin qui *fuit* vers la droite.
Une seule ombre portée par niveau de profondeur.

### 7. Du vrai contenu, jamais de lorem
Le faux texte transforme le contenu en « forme de texte » — un élément visuel — au lieu de
l'information réelle que l'utilisateur doit lire ou saisir. On dessine avec les **vrais noms**
(Jardin-forêt école, pôle Academy, Maëlle), les vraies dates, les vrais compteurs. C'est comme
ça qu'on ressent la friction que ressent l'utilisateur.
> Le lorem ipsum *« reduces text-based content to a visual design element instead of what it
> should be: valuable information someone is going to have to read. »* — *Getting Real*
> · <https://basecamp.com/gettingreal/11.4-use-real-words>

### 8. La copie est de l'interface — parle comme un humain
Le langage d'interface doit sonner comme **une personne**, pas comme un système. Micro-copie
chaude et simple plutôt que du jargon ou des libellés génériques. « On défriche les inconnues »,
pas « Figuring things out ». « Voici ce qui pousse aujourd'hui », pas « Dashboard ». Les mots
font partie du design, pas après-coup. (Rappel projet : les libellés sont en **français
d'après le design**, jamais l'anglais Basecamp verbatim.)
> · <https://basecamp.com/gettingreal/11.4-use-real-words>

### 9. Traiter l'utilisateur en personne — dessiner pour le calme
HEY a inversé les défauts du growth-hacking en se demandant comment le produit pouvait
**protéger l'attention** et **restaurer le calme**. Un objectif de design peut être un état
émotionnel (calme, confiance), pas seulement l'accomplissement d'une tâche. Terranova est un
outil interne qu'on ouvre 20 fois par jour : il doit reposer l'œil, pas l'agresser.
> · <https://37signals.com/podcast/designing-hey/>

### 10. Les contraintes sont un outil de design (appétit, pas estimation)
On fixe le temps, on fait varier le périmètre. Une estimation part d'un design et finit sur un
nombre ; un **appétit** part d'un nombre (« combien ça vaut ? ») et finit sur un design. La
contrainte force les décisions de clarté difficiles.
> *« Estimates start with a design and end with a number. Appetites start with a number and
> end with a design. »* — Ryan Singer, *Shape Up*
> · <https://basecamp.com/shapeup/1.2-chapter-03>

### 11. Façonner le travail : Problème, Appétit, Solution, Nids-de-poule, No-gos
Avant de construire un écran, on nomme ce qu'on résout, ce que ça vaut, la solution grossière,
et — explicitement — **ce qu'on ne fera pas**. Nommer les no-gos protège le périmètre autant
que nommer les features. (Aligné sur l'ISA du projet : périmètre in/out.)
> · <https://basecamp.com/shapeup/1.2-chapter-03>

### 12. Convention plutôt que configuration
Le fil conducteur DHH, de Rails à l'UI : des **défauts partagés et sensés** battent la
flexibilité infinie. Un pattern par intention, réutilisé partout (`shared/_interface_header`,
`shared/_section_header`, `shared/_empty`) — pas dix variantes d'en-tête faites main.

---

## Partie II — Le modèle UX Hotwire (comment le calme reste vif)

Le calme (principe 9) ne veut pas dire lent. La vivacité vient de Hotwire, pas d'un SPA.

- **13. HTML over the wire — le serveur détient la vérité.** On envoie du HTML, pas du JSON.
  Permissions, logique métier et rendu restent sur le serveur, dans un seul langage. C'est la
  posture anti-SPA (et l'invariant du projet : Turbo + Stimulus, **pas** de React).
  · <https://turbo.hotwired.dev/handbook/introduction>
- **14. L'échelle d'amélioration progressive : HTML → CSS → Frames → Streams → Stimulus → JS.**
  On part d'un HTML rendu serveur qui **marche sans JavaScript**, et on ne monte l'échelle que
  quand un vrai besoin apparaît. Le composant JS custom est le **dernier** recours, pas le premier.
  · <https://boringrails.com/articles/thinking-in-hotwire-progressive-enhancement/>
- **15. Turbo Drive — la vitesse d'un SPA sans SPA.** Turbo intercepte clics et soumissions,
  échange le corps sans rechargement complet, et **précharge au survol** (~500–800 ms de gain
  perçu par navigation). Zéro code de routage.
  · <https://turbo.hotwired.dev/handbook/drive>
- **16. Turbo Frames — décomposer la page, charger en différé.** On isole les régions
  indépendantes (aside d'activité, panneaux) dans des frames qui gèrent leur propre navigation
  et peuvent se charger *lazy*. L'unité naturelle de l'édition en ligne et des panneaux paresseux.
  · <https://turbo.hotwired.dev/handbook/frames>
- **17. Turbo Streams — mise à jour chirurgicale + temps réel.** Huit actions (append, prepend,
  replace, update, remove, before, after, refresh) ciblent un élément par ID. On met à jour
  *la ligne de liste*, pas toute la page — en réponse de formulaire ou poussé en direct.
  · <https://turbo.hotwired.dev/handbook/streams>
- **18. Stimulus — du JavaScript modeste qui décore, jamais qui possède.** Stimulus n'affiche
  pas de HTML ; il attache du comportement à du markup rendu serveur. L'état vit dans les
  attributs HTML, donc un contrôleur peut être jeté et se réinitialiser à l'identique depuis du
  HTML mis en cache. On **saupoudre** du comportement ; on ne construit pas une app JS.
  · <https://stimulus.hotwired.dev/handbook/origin>
- **19. Les petites équipes concourent sur la fidélité.** Hotwire est « une boîte à outils pour
  les petites équipes qui veulent rivaliser sur la fidélité et la portée avec de bien plus
  grosses équipes ». Moins de machinerie, plus de livraison — exactement notre cas (association).
  · <https://stimulus.hotwired.dev/handbook/origin>

**Règle de motion Terranova.** Toute animation passe par les tokens (`--duration-*`,
`--easing-*`) déjà définis dans `application.css`. Entrées douces (`--easing-spring`), sorties
franches (`--easing-exit`), respect **obligatoire** de `prefers-reduced-motion`. Une animation
ne doit jamais retenir le contenu : sans JS, tout est visible (principe 14).

---

## Partie III — Audit priorisé, écran par écran

Pour chaque écran : **écart au standard Basecamp** → **action concrète**. Priorité P0 (fait
mal tous les jours) → P2 (raffinement). La home est traitée dans cette PR ; le reste trace la
feuille de route.

### 🏠 Home — tableau de bord d'organisation  ·  **P0 — traité dans cette PR**
- **Écart** : la home empilait un en-tête + 4 pastilles de nav de même poids + boutons + dossiers
  + favoris + projets + templates + aside. Trop de niveaux de même intensité (viole #1, #4, #6) ;
  aucun épicentre clair (#2) ; le titre ne *dit* rien de l'état du jour (#8) ; pas de micro-vie (#18).
- **Action** (livrée) : épicentre = « ce qui bouge aujourd'hui ». Salutation forte + **une phrase
  humaine qui résume l'état réel** (projets actifs, personnes au travail). Nav rapide dégradée en
  liens calmes et secondaires. Sections unifiées via `shared/_section_header`. Cartes projet
  élevées (`.tn-card`, motion tokens). État vide de premier lancement **chaleureux** avec CTA
  primaire. Entrée en cascade douce des cartes via un contrôleur Stimulus `reveal`
  (progressive enhancement : visible sans JS, `prefers-reduced-motion` respecté).

### 📁 Page projet (`projects/show`)  ·  **P0**
- **Écart** : la grille d'outils traite tous les outils à poids égal ; l'en-tête projet peut
  manquer de la respiration Basecamp (grand titre, description en Garamond, actions calmes).
- **Action** : hiérarchiser les outils par usage réel (message board / to-dos en tête). En-tête
  projet = épicentre : nom en grand, description chaude, membres et actions en périphérie.
  Un seul bouton primaire. *(Hors périmètre de cette PR — un autre agent y travaille.)*

### 🎓 Lentille Academio  ·  **P1**
- **Écart** : écrans denses (listes d'activités, finances) qui penchent vers le tableur ; risque
  de filets/bordures porteurs de hiérarchie au lieu du type (#6).
- **Action** : appliquer `shared/_interface_header` (eyebrow + grand titre) systématiquement ;
  aérer les listes (rythme d'espacement, `.tn-row` au survol) ; sortir la hiérarchie des bordures.

### 🗂️ Lentille Administratio  ·  **P1**
- **Écart** : caisse, rapprochements, finances — le plus « outil interne » ; tentation de tout
  montrer d'un coup.
- **Action** : chemin commun d'abord (#4) — l'action fréquente en primaire, le reste en
  périphérie/replié. Chiffres alignés, tabulaires ; micro-copie humaine sur les états vides.

### 👥 Lentille Contacto  ·  **P1**
- **Écart** : listes de contacts/membres — cartes vs lignes incohérentes possibles.
- **Action** : un seul pattern de ligne-personne (avatar déterministe + nom + rôle), réutilisé ;
  recherche et filtres calmes ; état vide invitant (« Invite quelqu'un dans l'aventure »).

### 🌱 Lentille Planto  ·  **P2**
- **Écart** : grilles de plantation denses (données spatiales) — vite illisibles.
- **Action** : laisser la donnée respirer, couleur = information (pas décoration), légende claire,
  survol de cellule net. Épicentre = la grille, pas les contrôles.

---

## Partie III bis — Outils métier (recordables), priorité par usage

| Outil | Priorité | Écart au standard Basecamp | Action concrète |
|---|---|---|---|
| **Message board** | P0 | Le plus utilisé ; doit être l'écran le plus chaud et le plus lisible du produit. | Titre en grand, corps ActionText généreux (mesure ~66 car.), fil de commentaires aéré, un seul CTA « Écrire un message ». |
| **To-dos** | P0 | Les cases et le regroupement portent la clarté ; risque de densité. | Groupes espacés, case plum 22px (déjà au système), complété atténué, glisser-déposer fluide (Stimulus). État vide fêtant l'absence de tâche. |
| **Card table** | P1 | Colonnes Kanban — la couleur et le drag doivent être nets sans bruit. | Colonnes calmes, drop-zone déjà tokenisée (`.is-drag-over`), cartes `.tn-card`, éviter les ombres multiples. |
| **Calendrier / Planning** | P1 | Grille dense ; parité horaire déjà testée (`schedule-grid`). | Type pour la hiérarchie (jour/heure), aujourd'hui accentué sobrement, entrées lisibles, week-end atténué. |
| **Chat (Campfire)** | P2 | Flux temps réel — candidat idéal Turbo Streams (#17). | Lignes aérées, présence discrète, envoi optimiste, auto-scroll respectueux. |

---

## Partie III ter — Le système de formulaires (fondation transversale)

> Constat (Michael, 2026-07-06) : « beaucoup de formulaires semblent encore raw ».
> Cause racine : la charte avait les **contrôles** (`.input`, `.select`, `.btn`) mais
> aucun vocabulaire de **structure** — chaque vue improvisait labels, hints et erreurs.
> Réponse : un form builder maison + des classes de structure. **Tout nouveau
> formulaire passe par lui.**

### L'outillage
- **`tn_form_with`** (helper) → `form_with` avec **`TnFormBuilder`**
  (`app/form_builders/tn_form_builder.rb`). Structure épinglée par
  `test/helpers/tn_form_builder_test.rb`.
- **Une méthode par intention** : `f.text_row`, `f.email_row`, `f.url_row`,
  `f.number_row`, `f.date_row`, `f.textarea_row`, `f.rich_text_row`, `f.select_row`,
  `f.check_row`, `f.fieldset(legend:)`, `f.actions`, `f.submit`.
- **Trix pour tout contenu libre** (règle Michael, 2026-07-07) : un texte destiné
  à des humains s'édite en riche (`f.rich_text_row` / `rich_text_area_tag`), jamais
  en textarea nu — le HTML TipTap importé du legacy doit se RENDRE, pas s'afficher
  en code. `textarea_row` ne subsiste que pour les champs-listes machine-parsés
  (une entrée par ligne : packing_list, checklists, galeries) et les cellules du
  tableur Planto (éditeur canon des fiches botaniques). Épinglé par
  `test/integration/rich_textareas_test.rb`.
- **Un champ rendu = toujours la même chose** :
  `div.field > label.field-label + contrôle charte + p.field-hint + p.field-error`.
- **Erreurs inline** : le builder lit `object.errors[attr]` et rend le message **sous
  le champ fautif**, pose `aria-invalid="true"` et `aria-describedby` (le champ
  devient rouge via la règle `.input[aria-invalid]` existante). Le flash reste pour
  les erreurs globales ; le champ dit lui-même ce qui cloche.
- **Tailles** : par défaut la taille confortable de la charte (48 px) ; `size: :sm`
  pour les rangées denses des référentiels.

### Les règles (non négociables)
1. **Labels chauds, en bas-de-casse** (`.field-label`, 15 px semibold loam-800).
   Jamais de CAPITALES espacées pour un label de champ — les capitales sont réservées
   aux intitulés de *section* (`shared/_section_header`).
2. **Un bouton primaire par formulaire**, dans `f.actions` (`.form-actions`).
   Annuler = lien calme. Destructif = `.btn-danger` (texte danger, s'affirme au
   survol seulement) **toujours** accompagné d'un `turbo_confirm`.
3. **Le hint sous le champ, pas dans le placeholder.** Le placeholder montre un
   *exemple* (« Ferme des 4 Sources »), le hint explique (« Une entrée par ligne »).
4. **Groupes** : `f.fieldset(legend:)` pour les blocs cohérents (ex. emails
   automatiques) — pas des div-avec-bordure improvisées.
5. **Édition à la demande.** Une liste de référentiel LISTE (texte calme) ; l'édition
   vit sur la fiche (`edit`) ou derrière une divulgation `<details>`. Jamais N
   formulaires ouverts avec N boutons primaires sur une même page.

## Partie IV — Le fil conducteur

Si un seul principe devait survivre à la compaction : **l'interface doit disparaître**. Sur
chaque écran de Terranova, la personne qui plante des forêts comestibles doit voir *son travail*,
pas notre design. Le meilleur compliment qu'on puisse recevoir, c'est qu'on ne remarque rien —
juste que c'est clair, chaud, et rapide.

> *« Less, but better. »* — Dieter Rams, la lignée dont « less software » hérite.
> · <https://uxmag.com/articles/less-is-better>

---

### Sources primaires (37signals & Hotwire)
`books.37signals.com` · `basecamp.com/gettingreal` · `basecamp.com/shapeup` ·
`signalvnoise.com` · `37signals.com/podcast` · `turbo.hotwired.dev` · `stimulus.hotwired.dev`.
Recherche et synthèse : voir historique de la PR. Les citations sont tracées à des URLs réelles ;
la maxime « less but better » est de Dieter Rams (lignée de design), pas une citation 37signals.
