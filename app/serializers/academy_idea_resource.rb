# v2 : le formulaire d'une idée du carnet de l'Academy, pour la noter ou la
# modifier (`GET /api/v1/my/academy/ideas/new` et `…/idees/:id`), comme
# l'écran v1 `/academio/ideas/:id/edit` : titre, catégorie, notes en éditeur
# riche et tags. Les écritures passent par `POST`, `PATCH` et `DELETE
# /api/v1/academio/ideas`, les mêmes que l'écran v1 (même garde `academio`, même hub).
#
# Les notes sortent avec leurs fichiers joints (`notes_source_html`) et disent si
# l'éditeur sait les relire (`notes_editable`) ; une idée d'avant l'éditeur riche
# reprend son texte brut en paragraphes, comme `Academio::IdeasController#edit`.
class AcademyIdeaResource
  include Alba::Resource

  Page = Data.define(:idea, :categories, :tags)

  root_key :academy_idea

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:return_to) { |_| Academio::ReactLinks.ideas }
  attribute(:categories) { |p| p.categories }
  attribute(:notebook_tags) { |p| p.tags }

  attribute :idea do |p|
    idea = p.idea
    next nil unless idea

    editable = RichEditor.readable_back_with_attachments?(idea.notes)
    {
      id: idea.id,
      title: idea.title,
      category: idea.category.to_s,
      tags: idea.tags,
      notes: RichHtml.sanitized_html(idea.notes_html),
      notes_editable: editable,
      notes_source_html: (AcademyIdeaResource.source_notes(idea) if editable)
    }
  end

  # Les notes riches avec leurs pièces, ou le texte brut d'avant l'éditeur en paragraphes.
  def self.source_notes(idea) = idea.notes.present? ? RichBodyWithAttachments.source_html(idea.notes) : idea.notes_html
end
