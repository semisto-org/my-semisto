# v2 : le formulaire d'une idée du carnet de l'Academy, pour la noter ou la
# modifier (`GET /api/v1/my/academy/idees/nouvelle` et `…/idees/:id`), comme
# l'écran v1 `/academio/ideas/:id/edit` : titre, catégorie, notes en éditeur
# riche et tags. Les écritures passent par `POST`, `PATCH` et `DELETE
# /api/v1/academio/ideas`, les mêmes que l'écran v1 (même garde `academio`, même hub).
#
# Les notes sortent avec leurs fichiers joints (`notes_source_html`) et disent si
# l'éditeur sait les relire (`notes_editable`) ; une idée d'avant l'éditeur riche
# reprend son texte brut en paragraphes, comme `Academio::IdeasController#edit`.
class AcademyIdeeResource
  include Alba::Resource

  Page = Data.define(:idee, :categories, :tags)

  root_key :academy_idee

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:retour) { |_| Academio::LiensReact.idees }
  attribute(:categories) { |p| p.categories }
  attribute(:tags_du_carnet) { |p| p.tags }

  attribute :idee do |p|
    idee = p.idee
    next nil unless idee

    editable = EditeurRiche.relisible_avec_pieces?(idee.notes)
    {
      id: idee.id,
      titre: idee.title,
      categorie: idee.category.to_s,
      tags: idee.tags,
      notes: HtmlRiche.assaini(idee.notes_html),
      notes_editable: editable,
      notes_source_html: (AcademyIdeeResource.source_notes(idee) if editable)
    }
  end

  # Les notes riches avec leurs pièces, ou le texte brut d'avant l'éditeur en paragraphes.
  def self.source_notes(idee) = idee.notes.present? ? CorpsRicheAvecPieces.source_html(idee.notes) : idee.notes_html
end
