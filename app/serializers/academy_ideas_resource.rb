# v2 : le carnet d'idées de l'Academy (`GET /api/v1/my/academy/ideas`), comme
# l'écran v1 `/academio/ideas` le montre : titre, catégorie, tags et le texte
# des notes (l'aperçu), les mots cherchés (que l'écran surligne), et les
# filtres. Noter et modifier une idée (éditeur riche) ont leurs écrans React.
class AcademyIdeasResource
  include Alba::Resource

  Page = Data.define(:ideas, :total, :q, :categories, :tags, :category, :tag)

  root_key :academy_ideas

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:total, &:total)
  attribute(:filters) do |p|
    { q: p.q, category: p.category, tag: p.tag, categories: p.categories, tags: p.tags }
  end
  # Les mots que la v1 surligne (`IdeaNote.search_words`).
  attribute(:words) { |p| IdeaNote.search_words(p.q) }
  attribute :actions do |_|
    # « Nouvelle idée » ouvre son formulaire React ; l'activité née d'une idée
    # s'ouvre sur sa page (`{id}` à remplacer).
    { news_item: Academio::ReactLinks.new_idea, activity: Academio::ReactLinks.type_sessions("{id}") }
  end
  attribute :ideas do |p|
    p.ideas.map do |idea|
      { id: idea.id, title: idea.title, category: idea.category.presence, tags: idea.tags, preview: idea.notes_text.presence,
        edit: Academio::ReactLinks.idea(idea.id) }
    end
  end
end
