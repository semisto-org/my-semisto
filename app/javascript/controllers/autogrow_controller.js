import { Controller } from "@hotwired/stimulus"

// Un champ de texte qui grandit à son contenu.
//
// Les colonnes métier de la palette (fournisseur, période de plantation, taille,
// soins…) portent des phrases : « 1/3 des vieux bois chaque hiver », « Badigeon
// argile au printemps ». Dans un `input`, ce qui dépasse est COUPÉ NET — sans
// ellipse, sans indice. La sonde le mesurait depuis trois passes : jusqu'à
// 222 px de texte dans 139 px de champ, et rien à l'écran ne le disait.
//
// Une cellule de tableur enroule son texte : c'est ce qu'on fait ici. La touche
// Entrée valide (elle n'insère pas de ligne) — dans un tableau, elle veut dire
// « c'est écrit », pas « à la ligne ».
export default class extends Controller {
  connect() {
    this.grow()
    // La largeur d'une colonne change quand la fenêtre bouge : la hauteur suit.
    this.onResize = () => this.grow()
    window.addEventListener("resize", this.onResize)
  }

  disconnect() {
    window.removeEventListener("resize", this.onResize)
  }

  grow() {
    const el = this.element
    el.style.height = "auto"
    // `scrollHeight` mesure la boîte de contenu. En `border-box` — ce que pose
    // le reset — une hauteur égale à `scrollHeight` retire les bordures au
    // contenu, et la dernière ligne se retrouve rognée de deux pixels : le
    // défaut qu'on vient de corriger, en plus discret.
    const cs = getComputedStyle(el)
    const extra = cs.boxSizing === "border-box"
      ? parseFloat(cs.borderTopWidth) + parseFloat(cs.borderBottomWidth)
      : -(parseFloat(cs.paddingTop) + parseFloat(cs.paddingBottom))
    el.style.height = `${el.scrollHeight + extra}px`
  }

  commit(event) {
    event.preventDefault()
    this.element.blur()
  }
}
