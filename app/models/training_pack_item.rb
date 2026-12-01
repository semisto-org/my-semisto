# Phase 6b.2 — composition d'un pack : un tarif (ParticipantCategory) regroupé par un
# pack, en quantité `quantity`. Fidèle au legacy `academy/training_pack_item`
# (pack ↔ participant_category + quantity). Jointure pure (exclue de l'API, exposée
# via son pack). Unicité (pack, catégorie) garantie en base ET au modèle.
#
# Intégrité (ISC-204) : le pack et la catégorie doivent vivre sur la MÊME activité
# (même bucket) — un pack ne regroupe que les tarifs de son activité. La règle vit au
# niveau MODÈLE (le chemin d'écriture ne passe pas que par le contrôleur — leçon
# « spine invariants need model-level enforcement »).
class TrainingPackItem < ApplicationRecord
  belongs_to :training_pack
  belongs_to :participant_category

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :participant_category_id, uniqueness: { scope: :training_pack_id }
  validate :category_on_same_activity_as_pack

  private

  def category_on_same_activity_as_pack
    return if training_pack.blank? || participant_category.blank?

    pack_bucket = training_pack.recording&.bucket_id
    cat_bucket  = participant_category.recording&.bucket_id
    return if pack_bucket.present? && cat_bucket.present? && pack_bucket == cat_bucket

    errors.add(:participant_category, :other_activity,
      message: I18n.t("errors.training_pack_item.other_activity", default: "n'appartient pas à la même activité que le pack"))
  end
end
