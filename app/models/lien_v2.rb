# Où ouvrir un élément depuis l'app web v2 : sa page React quand elle existe,
# sinon `nil`, et l'appelant garde son chemin v1. Écrit une fois, lu par
# « Tout » (et bientôt « Mes boosts »).
#
# Une tâche n'a sa page React (`ProjectTodoPage`) que si elle vit dans le
# todoset d'un projet : la sous-tâche d'une carte, l'action d'une rétro ou une
# tâche hors projet y répondraient 404. La règle est celle de « Mes tâches »
# (`MesTaches`, `in_todoset`).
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
    return nil unless segment
    return nil if recording.recordable_type == "Todo" && !in_todoset?(recording)

    "/projets/#{recording.bucket_id}/#{segment}/#{recording.id}"
  end

  def self.in_todoset?(recording) = recording.bucket.is_a?(Project) && recording.ancestor_todoset.present?
end
