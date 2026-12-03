# v2 : les listes CHERCHÉES des champs « Client », « Fournisseur » et « Projet »
# d'Administratif (Michael : une liste de données dynamiques, contacts ou
# projets, se cherche toujours). Les écrans ne reçoivent plus la liste
# entière : ils demandent ce que la personne tape, dans le hub courant.
#
# Les contacts : la recherche et l'ordre du typeahead v1 (`Contact.recherche`,
# `tries_par_nom_affiche`, #1174), vingt au plus.
# Les projets : groupés par TYPE puis triés par nom, accents repliés, comme
# `shared/_project_field` avec `group_by: :kind` (ventilation d'une pièce,
# Michael, 2026-10-20). `ventiles` restreint aux projets déjà ventilés sur
# les dépenses ou les recettes du hub : la liste du filtre « Projet ventilé ».
module Administratio::ChoixCherches
  LIMITE = 20
  VENTILATIONS = { "depenses" => [ ExpenseAllocation, :expense_id, :expenses ], "recettes" => [ RevenueAllocation, :revenue_id, :revenues ] }.freeze

  module_function

  def contacts(hub, requete)
    q = requete.to_s.strip
    scope = q.present? ? hub.contacts.recherche(q) : hub.contacts
    scope.tries_par_nom_affiche.limit(LIMITE).map { |c| { cle: c.id.to_s, libelle: c.display_name.to_s } }
  end

  def projets(hub, requete, ventiles: nil)
    q = cle_de_tri(requete.to_s.strip)
    liste = projets_proposes(hub, ventiles).to_a
    liste = liste.select { |p| cle_de_tri(p.name).include?(q) } if q.present?
    liste.group_by(&:kind)
         .map { |kind, l| { libelle: I18n.t("enums.project_kind.#{kind}", default: kind.to_s), options: l.sort_by { |p| cle_de_tri(p.name) }.map { |p| { cle: p.id.to_s, libelle: p.name } } } }
         .sort_by { |g| cle_de_tri(g[:libelle]) }
  end

  def projets_proposes(hub, ventiles)
    modele, colonne, pieces = VENTILATIONS[ventiles]
    return hub.projects.active.where(is_template: false) unless modele

    hub.projects.where(id: modele.where(colonne => hub.public_send(pieces).select(:id)).select(:project_id))
  end

  def cle_de_tri(texte) = I18n.transliterate(texte.to_s).downcase
end
