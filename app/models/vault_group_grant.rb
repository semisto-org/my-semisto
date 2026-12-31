# frozen_string_literal: true

# Restriction d'un dossier de la Bibliothèque à un groupe du hub.
#
# Zéro ligne sur un dossier = ouvert à tous les membres actifs. Une ou
# plusieurs lignes = seuls les membres de CES groupes (qui sont aussi membres
# actifs) voient le dossier et ce qu'il contient. Un dossier enfant ne peut
# jamais rouvrir ce qu'un ancêtre a fermé.
class VaultGroupGrant < ApplicationRecord
  belongs_to :recording
  belongs_to :group

  validate :recording_is_folder
  validate :same_hub_group

  private

  def recording_is_folder
    return if recording&.recordable_type == "Vault"

    errors.add(:recording, :invalid)
  end

  def same_hub_group
    return if recording.nil? || group.nil?
    return if recording.bucket.is_a?(Library) && recording.bucket.hub_id == group.hub_id

    errors.add(:group, :invalid)
  end
end
