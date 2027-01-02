# Phase 6b (parité Academy, inc. 6) — une IDÉE d'activité du hub (backlog), reprise
# de legacy academy_idea_notes. Précède une activité : on note un concept de
# formation/visite (titre, contenu, catégorie, tags) avant de le concrétiser.
# Hub-scopé (patron TrainingType/TrainingHoliday, ISC-204) — pas un recordable
# (référentiel, exclu de l'API). Scories Notion non reprises.
#
# 2027-01-02 (Michael) : an idea is the card that prepares an activity, seven
# questions answered one by one (`IdeaCard`). A session is created from it
# (`Academio::SessionFromIdea`) and the card stays.
class IdeaNote < ApplicationRecord
  include AccentInsensitive
  include IdeaCard

  belongs_to :hub
  scope_regime :hub # ISC-204

  # Ce que l'écran et l'API laissent écrire — une seule liste, deux portes.
  EDITABLE_ATTRIBUTES = %i[title content notes category tags].freeze

  validates :title, presence: true

  # 2026-10-07 (Michael) — RETROUVER une note du carnet. La recherche lit tout ce
  # qu'une idée porte de texte : titre, catégorie, tags, notes riches (balises
  # ôtées, pour que « strong » ne trouve pas tout ce qui est en gras) et le texte
  # brut d'avant Lexxy. Accents et casse ignorés ; chaque MOT doit paraître
  # quelque part, dans n'importe quel champ — « greffe printemps » trouve l'idée
  # titrée « Greffe » et taguée « printemps ».
  SEARCH_FIELDS = [
    "idea_notes.title", "idea_notes.category", "idea_notes.content", "idea_notes.tags::text",
    "(SELECT regexp_replace(rt.body, '<[^>]*>', ' ', 'g') FROM action_text_rich_texts rt " \
    "WHERE rt.record_type = 'IdeaNote' AND rt.record_id = idea_notes.id AND rt.name = 'notes')"
  ].freeze

  def self.search_words(query) = query.to_s.split.uniq.first(8)

  scope :search_query, ->(query) {
    search_words(query).reduce(all) { |scope, word| scope.where(*ilike_unaccent(SEARCH_FIELDS, word)) }
  }
  scope :in_category, ->(category) { where("LOWER(idea_notes.category) = ?", category.to_s.downcase) }
  scope :taguees, ->(tag) { where("idea_notes.tags @> ?", [ tag.to_s ].to_json) }

  # Ce que le carnet propose dans ses filtres : les catégories et les tags
  # effectivement employés, sans doublon, triés.
  def self.categories_employees
    where.not(category: "").distinct.pluck(:category).uniq { |c| c.downcase }.sort_by { |c| I18n.transliterate(c).downcase }
  end

  def self.used_tags
    pluck(Arel.sql("DISTINCT jsonb_array_elements_text(idea_notes.tags)")).sort_by { |t| I18n.transliterate(t).downcase }
  end

  # Retour terrain du 2026-10-05 (Michael) : la « Description » devient des
  # « Notes » en éditeur riche (Lexxy), comme tout contenu libre du produit.
  # La colonne `content` reste : c'est le texte brut des idées d'avant (et de
  # l'import legacy). Tant qu'une idée n'a pas de notes riches, c'est lui qu'on
  # lit ; la première édition le reprend dans l'éditeur, puis le vide.
  has_rich_text :notes

  # Le texte des notes, pour l'aperçu de la carte.
  def notes_text
    return notes.to_plain_text if notes.present?

    html_content? ? ActionText::Content.new(content).to_plain_text : content.to_s
  end

  # Some imported notes hold HTML in the plain text column: read as such, never
  # shown with their tags.
  def html_content? = content.to_s.match?(%r{<(p|div|br|ul|ol|li|h[1-6]|strong|em|a)\b[^>]*>}i)

  # Le HTML des notes, pour l'éditeur et pour la promotion en activité.
  def notes_html
    return notes.body.to_html if notes.present?

    html_content? ? RichHtml.sanitized_html(content) : self.class.text_as_html(content)
  end

  # Le texte brut d'avant Lexxy, en paragraphes : une ligne vide sépare deux
  # paragraphes, un simple retour reste un saut de ligne. Échappé, jamais
  # interprété.
  def self.text_as_html(text)
    text.to_s.strip.split(/\n\s*\n/).map { |block| "<p>#{ERB::Util.h(block.strip).gsub("\n", "<br>")}</p>" }.join
  end

  # Tags : jsonb ⇒ tableau de chaînes ; écriture depuis un texte « a, b, c » ou un tableau.
  def tags = Array(self[:tags]).compact
  def tags=(value)
    list = value.is_a?(String) ? value.split(",") : Array(value)
    self[:tags] = list.map { |t| t.to_s.strip }.reject(&:blank?).uniq
  end

  def tags_text = tags.join(", ")

  # PROMOUVOIR — l'idée devient une activité. C'est le geste qui remplace l'ancien
  # statut « Idée » d'une activité : on ne crée plus une activité fantôme qu'on
  # étiquette « idée », on note l'idée dans le carnet, puis on la promeut quand elle
  # prend corps. L'idée disparaît du carnet : elle n'est pas dupliquée, elle est
  # DEVENUE l'activité. Partagé par l'écran et l'API.
  # Refonte, étape 6 (2026-10-17) — une activité est une entrée du CATALOGUE
  # (TrainingType), pas une session : la promotion rend le TrainingType créé,
  # ses notes reprennent celles de l'idée. On organise ensuite les sessions
  # depuis la page de l'activité (« Organiser une session »).
  # `name` : le nom corrigé dans la modale de promotion (par défaut, le titre).
  # Un nom déjà pris au catalogue lève RecordInvalid ; l'idée reste au carnet.
  def promote!(name: nil)
    transaction do
      activity = hub.training_types.create!(name: name.to_s.strip.presence || title, notes: notes_html)
      destroy!
      activity
    end
  end
end
