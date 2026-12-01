module Plant
  # ISC-1497→1499 — un lot : « documente les fiches muettes sur la rusticité »,
  # « documente le genre Prunus », ou une sélection du tableur. Il ne porte que
  # son périmètre ; sa progression se lit sur ses documentations.
  class DocumentationBatch < ApplicationRecord
    self.table_name = "plant_documentation_batches"

    scope_regime :global

    SCOPE_KINDS = %w[criterion genus selection].freeze
    # Au-delà, c'est un import qui s'ignore : on documente par tranches.
    CAP = 200
    # Une fiche documentée il y a moins que ça n'est pas relancée par un lot.
    COOLDOWN = 30.days

    belongs_to :requested_by, class_name: "User", optional: true
    has_many :documentations, class_name: "Plant::Documentation", foreign_key: :batch_id,
                              dependent: :nullify, inverse_of: :batch

    validates :scope_kind, inclusion: { in: SCOPE_KINDS }

    # Les fiches d'un périmètre qu'il vaut la peine d'envoyer : ni déjà en vol,
    # ni documentées récemment (relancer ne ferait que reproposer le refusé).
    def self.eligible(scope)
      recent = Plant::Documentation.where("created_at > ?", COOLDOWN.ago).select(:species_id)
      scope.where.not(id: recent).order(:latin_name).limit(CAP)
    end

    # ISC-805 — une salve depuis la sélection du tableur ne dépasse jamais ce
    # nombre de fiches.
    SELECTION_CAP = 25

    # LE PÉRIMÈTRE d'un lot, et son nom : `[scope, label]`, ou nil quand il n'a
    # pas de périmètre valable (critère hors liste close, genre introuvable).
    # Une seule définition pour les deux écrans de lancement et l'API
    # (`POST /api/v1/plant/documentation_batches`) — c'est elle qui décide de ce
    # qu'un lot englobe, jamais l'appelant.
    def self.perimeter(kind, field: nil, genus_id: nil, ids: nil)
      case kind.to_s
      when "criterion"
        field = field.to_s
        return unless Plant::Knowledge::DESIGN_FIELDS.include?(field)

        [ Plant::Knowledge.unknown_scope(field),
          I18n.t("planto.documentation.batch.criterion", field: Plant::Knowledge.field_label(field)) ]
      when "genus"
        genus = Plant::Genus.find_by(id: genus_id) or return
        [ Plant::Species.where(genus: genus).undocumented, I18n.t("planto.documentation.batch.genus", genus: genus.latin_name) ]
      when "selection"
        scope = Plant::Species.where(id: Array(ids).map(&:to_i).uniq.first(SELECTION_CAP))
        [ scope, I18n.t("planto.documentation.batch.selection", count: scope.count) ]
      end
    end

    def self.launch!(scope, kind:, label:, requested_by:)
      species = eligible(scope).to_a
      return nil if species.empty?

      transaction do
        batch = create!(scope_kind: kind, scope_label: label, requested_by: requested_by, total: species.size)
        species.each { Plant::Documentation.enqueue!(_1, requested_by: requested_by, batch: batch) }
        batch
      end
    end

    def finished_count = documentations.finished.count
    def in_flight? = documentations.in_flight.exists?
    def percent = total.zero? ? 100 : (100.0 * finished_count / total).round

    scope :active, -> { where(id: Plant::Documentation.in_flight.where.not(batch_id: nil).select(:batch_id)) }
  end
end
