# Les envois directs réservés (`POST /api/v1/direct_uploads`) mais jamais rattachés à une
# pièce (formulaire abandonné, photo choisie puis onglet fermé) : le blob et ses octets
# partent après `ApiDirectUpload::UNATTACHED_RETENTION`. Seuls les blobs réservés par
# l'API (marqueur `api_upload`) sont concernés.
class ApiDirectUploadPurgeJob < ApplicationJob
  queue_as :default

  def perform
    ApiDirectUpload.purge_unattached!
  end
end
