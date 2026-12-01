import { Controller } from "@hotwired/stimulus"

// Filtre client d'une liste de lignes — le champ tape, les lignes qui ne
// matchent pas se cachent. Générique : la ligne est une cible, le texte visible
// fait foi. Premier usage : les personnes pingables de la sidebar (2026-08-17).
//
// #1170 (ISC-1075) — LES GROUPES SUIVENT LEURS LIGNES. L'annuaire range ses
// cartes par dossier puis par type ; sans cette cible, filtrer laissait des
// intertitres seuls au-dessus du vide, et l'écran se lisait comme s'il restait
// des projets à voir. Cible OPTIONNELLE : les écrans sans groupe (la sidebar des
// pings) ne changent pas d'un iota.
//
// Une ligne marquée `data-list-filter-en-recherche` est l'inverse d'une ligne
// ordinaire au repos : cachée tant que le champ est vide, elle ne se montre que
// si elle répond à ce qu'on tape. Premier usage : les canaux des projets
// archivés dans l'« Aller à » de la Messagerie (2026-10-07).
export default class extends Controller {
  static targets = [ "row", "group" ]

  filter(event) {
    const q = (event.target.value || "").trim().toLowerCase()
    this.rowTargets.forEach((row) => {
      if (q === "") row.hidden = "listFilterEnRecherche" in row.dataset
      else row.hidden = !row.textContent.toLowerCase().includes(q)
    })
    this.groupTargets.forEach((group) => {
      const rows = group.querySelectorAll("[data-list-filter-target='row']")
      group.hidden = rows.length > 0 && Array.from(rows).every((row) => row.hidden)
    })
  }
}
