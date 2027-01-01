class Todolist < ApplicationRecord
  include Recordable
  include HillChartBroadcasting
  has_rich_text :description

  # LA LISTE DATÉE D'UNE RÉUNION d'avant 2027 (ISC-1054) : jusque-là, chaque
  # réunion composait la sienne. Aucune ne naît plus (Michael, 2027-01-01 : une
  # tâche va dans la liste de son sujet, `ScheduleEntry#default_task_list!`) ; la
  # colonne reconnaît celles qui restent (`MeetingAction#to_file?`).
  belongs_to :schedule_entry, optional: true

  # A MINI-PROJECT (Michael, 2027-01-01): a list of the hub's « Tâches » section
  # with an objective in one sentence, someone responsible and an end. Its steps
  # are its groups; its discussion, its comments. Written by `HubTodolist`.
  OBJECTIVE_MAX = 200
  MAX_FILES = 30
  belongs_to :responsible, class_name: "User", optional: true
  has_many_attached :files

  normalizes :objective, with: ->(v) { v.to_s.squish.presence }
  validates :objective, length: { maximum: OBJECTIVE_MAX }

  # Stable dot colours for lists tracked on the Hill Chart (ISC-138). Assigned
  # once when a list is first tracked, cycling through the palette per todoset.
  HILL_COLORS = %w[#15803d #b45309 #1d4ed8 #be185d #0f766e #7c3aed #c2410c #0369a1].freeze

  # Default starting spot on the hill ("FIGURING THINGS OUT", uphill) when a
  # list is first tracked.
  HILL_START = 15

  # Les colonnes qui CHANGENT le dessin de la colline. Une liste renommée le
  # change aussi (l'étiquette du point est son titre) — mais le titre vit sur le
  # `Recording`, pas ici : c'est `Recording` qui porte cette diffusion-là.
  HILL_FIELDS = %w[tracked_on_hill hill_position hill_color].freeze

  # ISC-892 — la diffusion se pose AU MODÈLE, pas au contrôleur : l'écran, l'API
  # et un job écrivent tous par ici.
  after_save_commit :broadcast_hill_chart!, if: :hill_fields_saved?

  def tracked_on_hill? = tracked_on_hill
  def hill_color_or_default = hill_color.presence || HILL_COLORS.first

  # ── Parité interface ↔ API (2026-10-05) — les gestes de l'écran ──────────────

  # Créer une liste dans un todoset : titre, description (le champ de leur
  # formulaire), et « Suivre cette liste sur la colline » dès la création.
  def self.add_to!(todoset, creator:, title:, description: nil, track_on_hill: false)
    recording = Recording.compose!(bucket: todoset.bucket, creator: creator, parent: todoset,
                                   recordable: new, title: title)
    recording.recordable.update!(description: description) if description.present?
    recording.recordable.track_on_hill!(todoset) if track_on_hill
    recording
  end

  # Renommer et/ou changer la description. Un titre vide est ignoré ; la
  # description ne bouge que si la clé est présente.
  def rename!(attrs)
    attrs = attrs.to_h.with_indifferent_access
    recording.update!(title: attrs[:title]) if attrs[:title].present?
    update!(description: attrs[:description]) if attrs.key?(:description)
    recording
  end

  # ISC-136 — poser le suivi sur la colline : couleur stable (la première libre
  # du todoset, sinon on cycle) et position de départ, UNE seule fois. Appelé
  # depuis la création et depuis le ••• d'après-coup — même geste, un endroit.
  def track_on_hill!(todoset)
    return if tracked_on_hill?

    update!(tracked_on_hill: true, hill_position: hill_position || HILL_START,
            hill_color: self.class.next_hill_color(todoset))
  end

  def untrack_on_hill! = update!(tracked_on_hill: false)

  def self.next_hill_color(todoset)
    used = todoset.children.where(recordable_type: "Todolist").active
                  .filter_map { |l| l.recordable.hill_color }
    (HILL_COLORS - used).first || HILL_COLORS[used.size % HILL_COLORS.size]
  end

  # #738 — l'ordre COMPLET des listes d'un todoset, relu du DOM. `scope` est la
  # portée de qui demande ; la liste système des tâches libres n'en fait pas
  # partie, et un id étranger n'est pas trouvé (404).
  def self.reorder_in!(todoset, entries, scope:)
    lists = scope.where(recordable_type: "Todolist", parent_id: todoset.id).without_loose_todolist
    Recording.transaction do
      Array(entries).each do |entry|
        entry = entry.to_h.with_indifferent_access
        lists.find(entry[:id].to_i).update!(position: entry[:position].to_i)
      end
    end
  end

  private

  # À la NAISSANCE d'une liste, `saved_changes` porte toutes ses colonnes : sans
  # ce cas particulier, créer une liste ordinaire diffuserait une colline qui n'a
  # pas bougé. Une liste créée DÉJÀ suivie, elle, a bien changé le dessin.
  def hill_fields_saved?
    return tracked_on_hill? if previously_new_record?

    saved_changes.keys.intersect?(HILL_FIELDS)
  end
end
