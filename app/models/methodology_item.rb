# 7b.4-V1.x T1 (ISC-513) — l'état d'UN nœud de la trame méthodologique Semisto
# pour UN projet. La trame elle-même est du code (`DesignMethodology`) ; ici ne
# vit que ce que l'équipe a coché et noté.
#
# Unicité (projet, node_key) : garantie sur la spine (`Recording`), comme les
# lignes de composition — l'API polymorphe passe par la même porte.
class MethodologyItem < ApplicationRecord
  include Recordable

  STATUSES = %w[todo done].freeze

  validates :status, inclusion: { in: STATUSES }
  validate :node_key_is_known

  def done? = status == "done"

  def toggle! = update!(status: done? ? "todo" : "done")

  # Parité interface ↔ API — COCHER un nœud de la trame, idempotent côté
  # produit : un nœud jamais touché naît « fait », un nœud déjà là BASCULE. Un
  # second enregistrement pour le même nœud est refusé par la spine. Écrit ici
  # (et non plus dans `Projects::MethodologyItemsController`) pour que l'API
  # coche par la même porte. Rend le recording du nœud.
  def self.cocher!(design:, node_key:, creator:)
    recording = design.recordings.active.where(recordable_type: name)
                      .joins("JOIN methodology_items ON methodology_items.id = recordings.recordable_id")
                      .where(methodology_items: { node_key: node_key }).order(:id).first
    return recording.tap { recording.recordable.toggle! } if recording

    Recording.compose!(bucket: design, creator: creator,
                       recordable: new(node_key: node_key, status: "done"),
                       title: DesignMethodology.label_for(node_key))
  end

  def step_key = DesignMethodology.step_for(node_key)

  private

  def node_key_is_known
    return if node_key.present? && DesignMethodology.valid_node_key?(node_key)
    errors.add(:node_key, :inclusion)
  end
end
