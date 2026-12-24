module MySemisto
  # 2026-12-15 (Michael) : les « Nouvelles du mois » publiées dans le projet
  # Semisto HQ déménagent dans la section Discussions du collectif. Chaque message
  # garde ses commentaires, lecteurs, abonnés et sa catégorie ; l'e-mail déjà
  # parti ne repart pas (`members_emailed_at` reste posé). Archivés compris,
  # corbeille exclue.
  class DemenagementDesNouvelles
    def initialize(hub, actor:)
      @hub = hub
      @actor = actor
    end

    def a_deplacer
      qg = Project.where(hub_id: @hub.id, kind: "hq").select(:id)
      Recording.where(bucket_type: "Project", bucket_id: qg, recordable_type: "Message", status: %w[active archived])
               .joins("JOIN messages m ON m.id = recordings.recordable_id")
               .joins("JOIN message_categories mc ON mc.id = m.message_category_id")
               .where("LOWER(mc.name) = LOWER(?)", NouvellesDuMois.categorie)
               .order(:created_at, :id)
    end

    # Rend les recordings déplacés. Tout ou rien.
    def deplacer!
      library = Library.ensure_for!(@hub, creator: @actor)
      liste = a_deplacer.to_a
      Recording.transaction { liste.each { |r| r.move_to_hub_messages!(library, actor: @actor) } }
      liste
    end
  end
end
