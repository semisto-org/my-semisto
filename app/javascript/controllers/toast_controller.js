import { Controller } from "@hotwired/stimulus"

// Le flash (notice/alert) MONTE en entrant, plutôt que d'apparaître d'un
// bloc — transition #22 « toast » du skill transitions-dev. Le message est
// déjà en flux normal dans le DOM au premier paint, servi avec la classe
// `.t-toast` (état de départ : invisible, translaté, flouté — cf. retours.
// css) ; c'est cette double frame de délai qui fait la différence entre
// « ça transitionne » et « ça apparaît déjà fait » : ajouter `.is-open`
// dans LE MÊME tick que le montage ne laisse au navigateur aucune peinture
// intermédiaire à partir de laquelle transitionner.
export default class extends Controller {
  connect() {
    requestAnimationFrame(() => {
      requestAnimationFrame(() => this.element.classList.add("is-open"))
    })
  }
}
