module Plant
  # Pouce levé d'un membre sur une fiche botanique. Un par membre et par fiche —
  # l'index unique le garantit en base, pas seulement dans le modèle : le geste est
  # un clic, et deux clics rapides ne doivent pas compter double.
  class Thumb < ApplicationRecord
    self.table_name = "plant_thumbs"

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

    scope_regime :global # la fiche est globale ; l'auteur est un membre

    validates :target_type, inclusion: { in: TARGET_TYPES }
    validates :member_id, uniqueness: { scope: %i[target_type target_id] }

    # Bascule : le même geste donne et retire. Renvoie true si le pouce est posé.
    def self.toggle!(target:, member:)
      existing = find_by(target: target, member: member)
      if existing
        existing.destroy!
        return false
      end

      create!(target: target, member: member)
      true
    rescue ActiveRecord::RecordNotUnique
      # Deux clics concurrents : le second retire, comme une bascule normale.
      find_by(target: target, member: member)&.destroy!
      false
    end
  end
end
