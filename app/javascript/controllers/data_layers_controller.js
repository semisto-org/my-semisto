import { Controller } from "@hotwired/stimulus"
import ConceptioPreferences from "conceptio_preferences"

// 7b.4-V1 T8b (ISC-500) — visibilité et opacité des calques de données WalOnMap.
//
// L'état est PERSONNEL — ce que je choisis d'avoir sous les yeux pendant que je
// dessine. Retour de Michael (2026-08-13) : poser un élément de faune ramenait
// tous les calques masqués. La cause n'est pas la faune : poser un élément,
// changer l'équidistance ou simplement recharger fait un aller-retour serveur
// complet, et l'état ne vivait que dans le DOM détruit au passage.
//
// #1192 (2026-09-10) — IL EST MAINTENANT CELUI DE L'UTILISATEUR, PAS DU
// NAVIGATEUR. Il vivait dans le `localStorage` : l'iPad du terrain et le poste
// du bureau avaient chacun le leur, une navigation privée n'en gardait aucun, et
// deux personnes sur le même poste héritaient l'une de l'autre. Il est rangé
// dans `User#view_preferences` (`ConceptioLayerPreferences`) ; le localStorage
// n'en est plus qu'un miroir pour le terrain sans réseau.
//
// DEUX CONSÉQUENCES sur ce contrôleur :
//
//  — **Il ne peint plus au montage.** L'opacité et l'œil arrivent RENDUS par le
//    serveur (`geo_layers`, ISC-1214) ; rejouer un `apply()` au `connect()`
//    refabriquerait le clignotement qu'on vient de supprimer. Seul le cas hors
//    ligne relit le miroir, parce que là le HTML servi peut venir du cache.
//  — **Il groupe ses écritures** (ISC-1217) : un glissement de curseur émet un
//    `input` par pixel ; c'est le magasin partagé qui n'en fait qu'une requête.
//
// Le modèle reste UNE valeur par calque : son opacité 0–100, où 0 veut dire
// éteint — la même chose que dit le catalogue du hub. `last` retient la dernière
// opacité utile pour que l'œil rallume le calque là où on l'avait laissé.
export default class extends Controller {
  static values = { design: String, concept: String, url: String, state: Object }

  connect() {
    this.store = new ConceptioPreferences({
      url: this.urlValue, conceptId: this.conceptValue, designId: this.designValue,
      // #1227 — l'état servi est la référence du trois-voies de la file
      // persistante. Ce magasin n'écrit que `geo` : il n'a pas à connaître le
      // reste, et c'est le canvas (qui connaît tout) qui rejoue la file.
      servi: { geo: this.stateValue || {} }
    })
    // L'état SERVI fait foi (il porte `last`, la dernière opacité utile) : plus
    // besoin du localStorage pour qu'un œil rallume le calque là où on l'avait
    // laissé — une navigation privée retrouve donc son réglage, ce qui était
    // précisément l'un des trois défauts relevés le 2026-09-10.
    this.geoState = { ...(this.stateValue || {}) }
    // Hors ligne, le HTML peut sortir du cache du service worker : c'est le seul
    // cas où le miroir local en sait plus que la page servie.
    if (navigator.onLine === false) {
      this.geoState = { ...this.geoState, ...(this.store.mirror().geo || {}) }
      this.apply(this.geoState)
    }
  }

  disconnect() {
    this.store?.stop()
  }

  toggle(event) {
    const kind = event.currentTarget.dataset.kind
    const entry = this.entryOf(kind)
    const current = entry.v
    // Rallumer un calque réglé à zéro n'affichait RIEN : l'œil s'allumait, le
    // calque restait invisible. On lui rend la dernière opacité utile.
    const next = current > 0 ? { v: 0, last: current } : { v: entry.last || 60, last: entry.last || 60 }
    this.record(kind, next)
  }

  opacity(event) {
    const kind = event.currentTarget.dataset.kind
    const v = Number(event.currentTarget.value)
    this.record(kind, { v, last: v > 0 ? v : this.entryOf(kind).last || 60 })
  }

  // L'écran d'abord (le geste doit répondre tout de suite), le rangement ensuite.
  record(kind, entry) {
    this.geoState[kind] = entry
    this.apply({ [kind]: entry })
    this.store.merge({ geo: { [kind]: entry } })
  }

  // Rejoue un état sur les trois surfaces qui doivent s'accorder : l'image (ou le
  // groupe de courbes) dans le SVG, l'œil, et le curseur. Les trois vivent dans
  // DEUX contrôleurs montés sur la page (le groupe SVG et le panneau) — d'où les
  // `document.querySelectorAll`.
  apply(state) {
    Object.entries(state).forEach(([kind, entry]) => {
      const v = Number(entry && entry.v)
      if (Number.isNaN(v)) return
      const el = this.layerEl(kind)
      if (el) {
        el.style.opacity = v / 100
        el.style.display = v > 0 ? "" : "none"
        el.removeAttribute("display")
      }
      document.querySelectorAll(`[data-action*="data-layers#toggle"][data-kind="${kind}"]`).forEach((eye) => {
        eye.classList.toggle("text-brand-600", v > 0)
        eye.classList.toggle("text-loam-300", v === 0)
      })
      document.querySelectorAll(`input[type="range"][data-kind="${kind}"]`).forEach((slider) => {
        slider.value = v
      })
    })
  }

  // L'opacité vue à l'écran fait foi : depuis #1192 elle est déjà la composition
  // du réglage du hub et de la préférence de l'utilisateur (`geo_layers`), donc
  // le premier geste part de ce qui est SOUS LES YEUX — jamais d'un défaut inventé.
  entryOf(kind) {
    const slider = document.querySelector(`input[type="range"][data-kind="${kind}"]`)
    const affiche = slider ? Number(slider.value) : 0
    const last = (this.geoState[kind] || {}).last
    return { v: affiche, last: last || (affiche > 0 ? affiche : 0) }
  }

  layerEl(kind) {
    return document.querySelector(`[data-layer="geo"] [data-geo-image="${kind}"]`)
  }
}
