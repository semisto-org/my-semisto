# v2 : le carnet d'idées de l'Academy (`GET /api/v1/my/academy/idees`), comme
# l'écran v1 `/academio/ideas` le montre : titre, catégorie, tags et le texte
# des notes (l'aperçu), les mots cherchés (que l'écran surligne), et les
# filtres. La création et l'édition (éditeur riche) restent des écrans v1.
class AcademyIdeesResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  Page = Data.define(:idees, :total, :q, :categories, :tags, :categorie, :tag)

  root_key :academy_idees

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:total, &:total)
  attribute(:filtres) do |p|
    { q: p.q, categorie: p.categorie, tag: p.tag, categories: p.categories, tags: p.tags }
  end
  # Les mots que la v1 surligne (`IdeaNote.mots_recherche`).
  attribute(:mots) { |p| IdeaNote.mots_recherche(p.q) }
  attribute :actions do |_|
    # « Nouvelle idée » ouvre le formulaire v1 déjà déplié ; l'activité née
    # d'une idée s'ouvre sur sa page v1 (`{id}` à remplacer).
    { nouvelle: CHEMINS.academio_ideas_path(nouveau: 1), activite: "#{CHEMINS.academio_activities_path}/{id}" }
  end
  attribute :idees do |p|
    p.idees.map do |idee|
      { id: idee.id, titre: idee.title, categorie: idee.category.presence, tags: idee.tags, apercu: idee.notes_text.presence,
        modifier: CHEMINS.edit_academio_idea_path(idee) }
    end
  end
end
