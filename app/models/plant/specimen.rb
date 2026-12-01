module Plant
  # Une plante RÉELLEMENT plantée quelque part, rattachée à sa fiche botanique.
  #
  # C'est le retour du terrain sur le référentiel : une fiche cesse d'être une
  # compilation de sources pour devenir un savoir situé — « planté aux Griants en
  # 2021, toujours là ». Le pont avec le catalogue est le nom scientifique
  # (99,8 % des espèces legacy s'y retrouvent), jamais l'identifiant legacy.
  #
  # La donnée est inégale et on l'assume : l'état sanitaire n'est renseigné que
  # sur 3 % des lignes, le statut sur 46 %. On agrège donc ce qui EXISTE et on ne
  # publie jamais un taux de survie que la donnée ne porte pas.
  class Specimen < ApplicationRecord
    self.table_name = "plant_specimens"

    # Les statuts legacy qui signifient « cette plante n'est plus là ».
    GONE_STATUSES = [ "Mort", "mort", "Morte" ].freeze
    # Ceux qui signifient « pas encore en terre » — un projet n'est pas une preuve.
    PLANNED_STATUSES = [ "Sur plan", "À placer", "En attente de plantation", "À confirmer" ].freeze

    belongs_to :species, class_name: "Plant::Species"
    belongs_to :variety, class_name: "Plant::Variety", optional: true

    scope_regime :global # le terrain de l'association, comme la botanique qu'il documente

    validates :legacy_id, uniqueness: true, allow_nil: true

    scope :planted, -> { where.not(status: PLANNED_STATUSES) }
    scope :chronological, -> { order(Arel.sql("planted_on DESC NULLS LAST")) }

    def gone? = GONE_STATUSES.include?(status)
    def planned? = PLANNED_STATUSES.include?(status)
    def place = location_name.presence || zone_name.presence
  end
end
