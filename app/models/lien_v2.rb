# Où ouvrir un élément depuis l'app web v2 : sa page React quand elle existe
# (message, document, fichier envoyé, lien cloud, tâche), sinon `nil`, et
# l'appelant garde son chemin v1. Écrit une fois, lu par « Tout » et « Mes
# boosts ».
module LienV2
  APP_PATHS = {
    "Message" => "messages",
    "Document" => "documents/document",
    "Upload" => "documents/fichier",
    "CloudLink" => "documents/lien",
    "Todo" => "todos"
  }.freeze

  def self.app_path(recording)
    segment = APP_PATHS[recording.recordable_type]
    segment && "/projets/#{recording.bucket_id}/#{segment}/#{recording.id}"
  end
end
