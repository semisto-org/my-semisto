import { Controller } from "@hotwired/stimulus"
import TrayController from "controllers/tray_controller"

// #784 — le lanceur de la popup « Mes tâches ». Il n'est plus un `<details>`
// (l'onglet ouvre un overlay large), mais il doit garder la règle de la barre :
// ouvrir quelque chose au-dessus d'elle referme les panneaux ancrés — sinon un
// panneau resterait à dépasser sous le fond assombri de la modale.
//
// La règle n'est pas réécrite ici : elle est appelée là où elle vit déjà
// (`TrayController.closeAll`), pour qu'un seul endroit décide de ce qui ferme quoi.
export default class extends Controller {
  closeTrays() {
    TrayController.closeAll()
  }
}
