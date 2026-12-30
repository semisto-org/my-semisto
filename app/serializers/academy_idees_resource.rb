# v2 : le carnet d'idées de l'Academy (`GET /api/v1/my/academy/ideas`), comme
# l'écran v1 `/academio/ideas` le montre : titre, catégorie, tags et le texte
# des notes (l'aperçu), les mots cherchés (que l'écran surligne), et les
# filtres. Noter et modifier une idée (éditeur riche) ont leurs écrans React.
class AcademyIdeesResource
  include Alba::Resource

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
    # « Nouvelle idée » ouvre son formulaire React ; l'activité née d'une idée
    # s'ouvre sur sa page (`{id}` à remplacer).
    { nouvelle: Academio::LiensReact.idee_neuve, activite: Academio::LiensReact.type_sessions("{id}") }
  end
  attribute :idees do |p|
    p.idees.map do |idea|
      { id: idea.id, titre: idea.title, categorie: idea.category.presence, tags: idea.tags, apercu: idea.notes_text.presence,
        modifier: Academio::LiensReact.idee(idea.id) }
    end
  end
end
