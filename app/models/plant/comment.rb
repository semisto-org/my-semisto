module Plant
  # Commentaire d'un membre sur une espèce ou une variété (polymorphe, comme les
  # annexes botaniques existantes — `Plant::Note`, `Plant::Photo`).
  #
  # Partagé et attribué : la base botanique est un bien commun de concepteurs, et un
  # retour d'expérience (« drageonne beaucoup en sol léger ») ne vaut que s'il est lu
  # par les autres. Chacun ne peut effacer que le sien.
  #
  # Distinct de `Plant::Note`, qui est la note CURATORIALE d'un contributeur du
  # catalogue : deux voix différentes, deux tables.
  class Comment < ApplicationRecord
    self.table_name = "plant_comments"

    # Les deux fiches auxquelles ce geste peut se rattacher. La table associe le
    # NOM au CLASSE, et non l'inverse : `resolve_target` des contrôleurs y lit
    # directement la classe au lieu de `constantize`r un paramètre d'URL. La
    # liste close était déjà là et la garde tenait — mais elle tenait dans une
    # ligne qu'aucun analyseur ne peut suivre, et une garde qu'on ne peut pas
    # lire est une garde qu'on finit par déplacer.
    TARGET_CLASSES = { "Plant::Species" => "Plant::Species", "Plant::Variety" => "Plant::Variety" }.freeze
    TARGET_TYPES = TARGET_CLASSES.keys.freeze

    # La classe autorisée pour ce nom, ou nil. Jamais de constantisation d'un
    # paramètre : c'est une table de correspondance, pas une réflexion.
    def self.target_class(name)
      case TARGET_CLASSES[name.to_s]
      when "Plant::Species" then ::Plant::Species
      when "Plant::Variety" then ::Plant::Variety
      end
    end

    belongs_to :target, polymorphic: true
    belongs_to :member

    scope_regime :global # la fiche commentée est globale ; l'auteur est un membre

    # Texte riche : un retour de terrain se raconte avec une photo de la plante à
    # trois ans, une liste, un lien. ActionText porte l'éditeur ET les pièces
    # jointes du reste de l'app — pas de stockage d'images parallèle.
    has_rich_text :rich_body

    validate :rich_body_present
    validates :target_type, inclusion: { in: TARGET_TYPES }

    scope :chronological, -> { order(:created_at) }

    def deletable_by?(member) = member_id == member&.id

    private

    # Un commentaire vide n'existe pas — et « vide » inclut le paragraphe blanc que
    # laisse un éditeur riche quand on valide sans rien écrire.
    def rich_body_present
      return if rich_body.present? && rich_body.to_plain_text.strip.present?

      errors.add(:rich_body, :blank)
    end
  end
end
