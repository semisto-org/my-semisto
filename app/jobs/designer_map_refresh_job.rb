# Relit une carte du Semisto Designer et garde ce qu'en montre la tuile
# (`Tool#designer_card`). Lancé à l'installation de l'outil, quand son URL
# change, puis quand la page du projet trouve une lecture périmée — jamais
# pendant le rendu de la page.
class DesignerMapRefreshJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  def perform(tool, transport: SemistoDesigner::Transport.new)
    return unless tool.kind == "designer_map" && SemistoDesigner.configured?

    map_id = tool.designer_map_id
    return unless map_id

    tool.store_designer_card!(SemistoDesigner::Card.fetch(map_id, transport: transport))
  rescue SemistoDesigner::Error => e
    # Carte inaccessible au jeton, Designer en panne : la tuile garde sa
    # dernière lecture (ou reste un simple lien), on réessaiera au prochain
    # passage sur la page.
    Rails.logger.warn("[designer] carte #{map_id} : #{e.message}")
  end
end
