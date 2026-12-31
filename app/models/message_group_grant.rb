# frozen_string_literal: true

# Restriction d'un message de la section « Discussions » du collectif à un groupe.
#
# Zéro ligne sur un message = visible par tous les membres actifs du hub. Une
# ou plusieurs lignes = seuls les membres de CES groupes (qui sont aussi
# membres actifs) le voient, avec ses commentaires. L'auteur le voit toujours.
# La règle de lecture vit dans `Bibliotheque` (SQL et Ruby), jamais ici.
class MessageGroupGrant < ApplicationRecord
  belongs_to :recording
  belongs_to :group

  validate :recording_is_collective_message
  validate :same_hub_group

  private

  def recording_is_collective_message
    return if recording&.recordable_type == "Message" && recording.bucket.is_a?(Library)

    errors.add(:recording, :invalid)
  end

  def same_hub_group
    return if recording.nil? || group.nil?
    return if recording.bucket.respond_to?(:hub_id) && recording.bucket.hub_id == group.hub_id

    errors.add(:group, :invalid)
  end
end
