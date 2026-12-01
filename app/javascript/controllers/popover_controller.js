import { Controller } from "@hotwired/stimulus"

// LE COMPORTEMENT D'UN PANNEAU FLOTTANT PORTÉ PAR UN `<details>` NATIF.
//
// Le `<details>` fait déjà l'essentiel : ouvrir/fermer au clavier (Entrée,
// Espace), parcourir au Tab, sémantique correcte, et surtout MARCHER SANS
// JAVASCRIPT — ses liens sont de vraies ancres. Ce contrôleur n'ajoute que les
// trois choses que le natif ne fait pas, et qui ont chacune été signalées par
// un utilisateur.
//
// ── #887 — REFERMER AU CLIC EXTÉRIEUR ET À ÉCHAP ─────────────────────────────
//
// Écrit générique (`popover`) parce qu'il ne connaissait rien du calendrier :
// c'était le troisième écran du dépôt qui recopiait ces six lignes.
//
// ── #1281 — « la fenêtre reste ouverte même si tu cliques ailleurs » ─────────
//
// Le retour ne dit pas « le panneau des abonnés », il dit « ce genre de
// fenêtres ». Le « parfois » de l'auteur se mesure : les menus bâtis sur
// `overflow-menu` se referment tout seuls (leur contrôleur pose un écouteur sur
// le document depuis toujours), ceux bâtis sur un `<details>` nu ne se
// referment pas. Deux familles de panneaux, deux gestes différents pour le même
// objet à l'écran — d'où l'impression d'aléa. Le remède n'est pas un second
// mécanisme, c'est CE contrôleur-ci, posé sur les `<details>` qui flottent.
//
// ── #1280 — UN CONTENEUR À DÉFILEMENT ROGNE LE MENU ──────────────────────────
//
// « Quand tu mets le premier message sur un canal (ex: chat), si l'on clique
// sur les 3 points, il n'y a que la moitié qui s'affiche. » Mesuré le
// 2026-09-18 sur un salon d'UN message, en 1440×757 : le fil `#campfire_lines`
// est un `overflow-y-auto` qui va de y=157 à **y=561** ; le panneau du ···
// s'ouvre de **y=540 à y=853**. Vingt et un pixels sur trois cent treize
// restent visibles — le reste est coupé net par le bord du conteneur.
// `document.elementFromPoint` au milieu du panneau rendait `main.mx-auto` :
// la page DERRIÈRE le menu. Le nœud existe, il a une boîte, Capybara le dit
// « visible » ; seule une question de position ou de cliquabilité voit le
// défaut (même piège que #1053 et #1084).
//
// Pourquoi le salon et pas les autres écrans : son fil est en
// `flex-col-reverse`, donc le PREMIER message se rend EN BAS du conteneur,
// collé au composer. Un panneau ancré en `top-full` n'a plus un pixel devant
// lui. La seconde phrase du retour — « faudrait que le premier message
// apparaisse tout en haut » — est le contournement que l'auteur a imaginé, pas
// le défaut : remonter le message ne ferait que déplacer le rognage vers le
// dernier message d'une conversation pleine.
//
// CE QUI EST FAIT, ET CE QUI NE L'EST PAS.
//   · On ne touche à RIEN quand la boîte naturelle du panneau tient dans le
//     cadre de coupe (l'intersection de tous les conteneurs qui rognent, et de
//     la fenêtre). C'est l'invariant de #1084 : là où l'ancrage CSS tient, le
//     panneau reste au pixel près là où la vue l'a mis, aucun style en ligne
//     n'est posé. Le sélecteur de mois du calendrier, qui n'a aucun ancêtre
//     rogneur, ne voit jamais passer une ligne de ce code.
//   · Quand il déborde, le panneau passe en `position: fixed` — le seul
//     changement qui le sorte VRAIMENT du conteneur défilant ; un simple
//     retournement vers le haut règle le cas mesuré mais échoue dès que le
//     panneau est plus haut que le conteneur (un salon sur un écran court,
//     clavier mobile ouvert), et un `overflow: visible` posé sur le fil lui
//     retirerait son défilement, c'est-à-dire sa raison d'être.
//   · Il est posé à sa position NATURELLE relue à l'écran (donc l'ancrage de la
//     vue — `right-0`, `left-0`, `top-full` — est respecté sans que ce fichier
//     ait à le connaître), puis contraint à la fenêtre : on retourne au-dessus
//     du déclencheur s'il n'y a pas la place dessous, et on ne paie que ce que
//     le débordement coûte.
//   · Tant qu'il est ouvert, il suit son déclencheur : le moindre défilement,
//     le moindre redimensionnement le remesure (dans un `requestAnimationFrame`
//     — un fil de chat émet des dizaines d'événements de défilement par
//     seconde). Sans ça, un panneau `fixed` resterait planté en l'air pendant
//     que le message, lui, remonte.
export default class extends Controller {
  // La MARGE DE SÉCURITÉ d'un panneau recalé : il ne se colle pas au bord de
  // l'écran, il s'en tient à distance de l'ombre qu'il porte (`shadow-lg`).
  // Même constante, même raison que dans `overflow_menu_controller`.
  static MARGE = 8

  connect() {
    this.dehors = (event) => {
      if (!this.element.open) return
      if (this.element.contains(event.target)) return
      this.element.open = false
    }
    this.echap = (event) => {
      if (event.key !== "Escape" || !this.element.open) return
      this.element.open = false
      // Le focus revient à la poignée : sinon Échap laisse le clavier nulle part.
      this.element.querySelector("summary")?.focus()
    }
    this.bascule = () => { this.element.open ? this.#surveiller() : this.#relacher() }
    this.reposer = () => {
      if (this.trame) return
      this.trame = requestAnimationFrame(() => { this.trame = null; this.#recadrer() })
    }
    document.addEventListener("click", this.dehors, true)
    document.addEventListener("keydown", this.echap)
    this.element.addEventListener("toggle", this.bascule)
    // Un panneau garni à la demande (le ··· d'une ligne de la Messagerie) change
    // de taille en arrivant : on le remesure.
    this.element.addEventListener("turbo:frame-load", this.reposer)
    // Un `<details open>` rendu ouvert par le serveur, ou réadopté par Turbo
    // déjà ouvert, n'émettra jamais son `toggle` : on le prend tel qu'il est.
    if (this.element.open) this.#surveiller()
  }

  disconnect() {
    document.removeEventListener("click", this.dehors, true)
    document.removeEventListener("keydown", this.echap)
    this.element.removeEventListener("toggle", this.bascule)
    this.element.removeEventListener("turbo:frame-load", this.reposer)
    this.#relacher()
  }

  #surveiller() {
    // En capture : le défilement ne remonte pas, et c'est justement le
    // défilement d'un ANCÊTRE (le fil du salon) qui déplace le déclencheur.
    document.addEventListener("scroll", this.reposer, true)
    window.addEventListener("resize", this.reposer)
    this.#recadrer()
  }

  #relacher() {
    document.removeEventListener("scroll", this.reposer, true)
    window.removeEventListener("resize", this.reposer)
    if (this.trame) { cancelAnimationFrame(this.trame); this.trame = null }
    const panneau = this.#panneau()
    if (panneau) this.#rendre(panneau)
  }

  // Le panneau flottant d'un `<details>` : son premier enfant direct, hors
  // `<summary>`, que la feuille de style positionne. Un `<details>` de
  // divulgation ordinaire (un accordéon) n'en a aucun — le contrôleur y serait
  // sans effet, ce qui est le comportement voulu.
  #panneau() {
    return Array.from(this.element.children).find((enfant) => {
      if (enfant.tagName === "SUMMARY") return false
      const position = getComputedStyle(enfant).position
      return position === "absolute" || position === "fixed"
    }) || null
  }

  #rendre(panneau) {
    for (const propriete of [ "position", "left", "top", "right", "bottom", "margin", "maxHeight", "overflowY" ]) {
      panneau.style[propriete] = ""
    }
  }

  // Le CADRE DE COUPE : l'intersection de la fenêtre (moins la marge) et de
  // tous les ancêtres qui rognent. Un ancêtre rogne dès qu'un de ses deux axes
  // n'est pas `visible` — et c'est bien deux axes qu'il faut lire : le fil du
  // salon ne déclare que `overflow-y: auto`, mais la spec en fait alors
  // `overflow-x: auto` aussi, et le panneau est coupé dans les deux sens.
  #cadreDeCoupe(panneau) {
    const marge = this.constructor.MARGE
    const cadre = {
      gauche: marge,
      haut: marge,
      droite: document.documentElement.clientWidth - marge,
      bas: document.documentElement.clientHeight - marge
    }
    let noeud = panneau.parentElement
    while (noeud && noeud !== document.body) {
      const style = getComputedStyle(noeud)
      if (style.overflowX !== "visible" || style.overflowY !== "visible") {
        const r = noeud.getBoundingClientRect()
        cadre.gauche = Math.max(cadre.gauche, r.left)
        cadre.haut = Math.max(cadre.haut, r.top)
        cadre.droite = Math.min(cadre.droite, r.right)
        cadre.bas = Math.min(cadre.bas, r.bottom)
      }
      noeud = noeud.parentElement
    }
    return cadre
  }

  #recadrer() {
    if (!this.element.open) return
    const panneau = this.#panneau()
    const resume = this.element.querySelector("summary")
    if (!panneau || !resume) return

    // On remet les styles en ligne à zéro AVANT de mesurer : sans ça, la
    // deuxième mesure porterait sur le recalage de la première et le
    // cumulerait. C'est aussi ce qui rend la méthode rejouable à chaque
    // défilement sans dériver.
    this.#rendre(panneau)

    // La boîte NATURELLE du panneau, celle que la vue a décidée. Le rognage ne
    // la change pas : `getBoundingClientRect` rend la boîte de mise en page,
    // pas la portion peinte — c'est pour ça qu'on peut lire l'ancrage voulu
    // alors même que 93 % du menu est invisible.
    const p = panneau.getBoundingClientRect()
    const s = resume.getBoundingClientRect()
    const cadre = this.#cadreDeCoupe(panneau)

    const tient = p.left >= cadre.gauche - 0.5 && p.right <= cadre.droite + 0.5 &&
                  p.top >= cadre.haut - 0.5 && p.bottom <= cadre.bas + 0.5
    if (tient) return // il y a la place : on ne touche à rien

    const marge = this.constructor.MARGE
    const vue = { largeur: document.documentElement.clientWidth, hauteur: document.documentElement.clientHeight }
    const largeur = p.width
    const hauteurNaturelle = p.height
    const hauteur = Math.min(hauteurNaturelle, vue.hauteur - 2 * marge)

    // L'écart que la vue a posé entre le déclencheur et le panneau (`mt-1`) :
    // il est rendu à l'identique de l'autre côté quand on retourne le panneau,
    // pour que rien ne saute à l'œil.
    const ecart = Math.max(0, p.top - s.bottom)

    let gauche = p.left
    if (gauche + largeur > vue.largeur - marge) gauche = vue.largeur - marge - largeur
    // La borne gauche est appliquée EN DERNIER, à dessein : un panneau plus
    // large que la fenêtre entière vaut mieux débordant par la droite (là où le
    // doigt le fera défiler) que par la gauche, où il n'existe plus.
    if (gauche < marge) gauche = marge

    let haut = p.top
    if (haut + hauteur > vue.hauteur - marge) {
      const auDessus = s.top - ecart - hauteur
      haut = auDessus >= marge ? auDessus : vue.hauteur - marge - hauteur
    }
    if (haut < marge) haut = marge

    panneau.style.position = "fixed"
    panneau.style.margin = "0"
    panneau.style.right = "auto"
    panneau.style.bottom = "auto"
    panneau.style.left = `${Math.round(gauche)}px`
    panneau.style.top = `${Math.round(haut)}px`
    // Un panneau plus haut que la fenêtre ne peut pas « tenir » : il défile
    // sur lui-même plutôt que de sortir par le haut, où l'on ne le retrouve pas.
    if (hauteur < hauteurNaturelle) {
      panneau.style.maxHeight = `${Math.round(hauteur)}px`
      panneau.style.overflowY = "auto"
    }
  }
}
