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

  validate :recording_est_un_dossier
  validate :groupe_du_meme_hub

  private

  def recording_est_un_dossier
    return if recording&.recordable_type == "Vault"

    errors.add(:recording, :invalid)
  end

  def groupe_du_meme_hub
    return if recording.nil? || group.nil?
    return if recording.bucket.is_a?(Library) && recording.bucket.hub_id == group.hub_id

    errors.add(:group, :invalid)
  end
end
