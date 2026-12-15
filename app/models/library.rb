# frozen_string_literal: true

# Bibliothèque d'un collectif — seau de spine hors projet.
#
# Un dossier, un fichier, un lien ou un document qui vit ici n'appartient à
# AUCUN projet. La racine est un `Vault` ; les enfants s'y rangent comme dans
# le coffre d'un projet, avec le même seau `Library`.
class Library < ApplicationRecord
  belongs_to :hub
  scope_regime :hub
  belongs_to :root_recording, class_name: "Recording", optional: true
  has_many :recordings, as: :bucket, dependent: :destroy

  validates :hub_id, uniqueness: true

  # Une bibliothèque par hub (hors hub produit). Idempotent.
  def self.ensure_for!(hub, creator:)
    return nil if hub.nil? || hub.product?

    find_or_create_by!(hub: hub) do |_library|
      # root created after insert — see ensure_root!
    end.tap { |library| library.ensure_root!(creator) }
  end

  def ensure_root!(creator)
    return root_recording if root_recording&.recordable_type == "Vault"

    root = Recording.compose!(
      bucket: self,
      creator: creator,
      recordable: Vault.new,
      title: I18n.t("bibliotheque.racine", default: "Bibliothèque")
    )
    update!(root_recording: root)
    root
  end

  # Même signature que Project#writable_by? — la garde de spine s'y adosse.
  def writable_by?(user) = Bibliotheque.membre_actif?(user, hub)

  def name = I18n.t("bibliotheque.nom", default: "Bibliothèque")
end
