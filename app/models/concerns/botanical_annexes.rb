# Phase 7 — factorise les annexes polymorphes d'une fiche botanique (Genus,
# Species, Variety) : noms communs, références, photos, notes. Les annexes
# pointent la fiche via `target` polymorphe (target_type = "Plant::Species"…).
# Inclus APRÈS `scope_regime :global` sur chaque fiche.
module BotanicalAnnexes
  extend ActiveSupport::Concern

  included do
    has_many :common_names, class_name: "Plant::CommonName", as: :target, dependent: :destroy, inverse_of: :target
    has_many :references,   class_name: "Plant::Reference",  as: :target, dependent: :destroy, inverse_of: :target
    has_many :photos,       class_name: "Plant::Photo",      as: :target, dependent: :destroy, inverse_of: :target
    has_many :notes,        class_name: "Plant::Note",       as: :target, dependent: :destroy, inverse_of: :target
    # Commentaires des membres (portail) — même mécanique polymorphe que les annexes
    # curatoriales, voix différente (cf. Plant::Comment).
    has_many :member_comments, class_name: "Plant::Comment", as: :target, dependent: :destroy, inverse_of: :target
    # Pouces levés des membres (portail) : un vote d'estime entre pairs.
    has_many :thumbs, class_name: "Plant::Thumb", as: :target, dependent: :destroy, inverse_of: :target
    has_many :thumbed_by, through: :thumbs, source: :member
    # ISC-803 — propositions de Nova en attente de relecture humaine.
    has_many :suggestions, class_name: "Plant::Suggestion", as: :target, dependent: :destroy, inverse_of: :target
  end

  # Noms communs français (les plus utiles à l'affichage de la fiche).
  def common_names_in(language = "fr")
    common_names.select { |cn| cn.language == language }
  end
end
