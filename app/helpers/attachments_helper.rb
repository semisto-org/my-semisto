module AttachmentsHelper
  # ISC-367 — le corps d'un document rend ses pièces jointes via
  # `active_storage/blobs/_blob`. Avant d'y pointer une URL, il faut savoir si le
  # fichier est réellement là : une base de dev importée porte des blobs dont le
  # fichier manque du disque, et le partial rendrait alors une image cassée et un
  # lien mort au milieu du texte. Un blob absent doit dégrader la pièce jointe,
  # jamais le document qui la contient.
  def attachment_blob_available?(blob)
    blob.present? && blob.service.exist?(blob.key)
  rescue StandardError
    false
  end
end
