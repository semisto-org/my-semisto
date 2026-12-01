# ISC-1159 (#1184) — LA FEUILLE DE ROUTE.
#
# Trois colonnes de LECTURE : Planifié · En cours · Livré. Aucun geste, aucun
# glisser-déposer — ce n'est pas un kanban (D2 : « le kanban de Basecamp n'est
# pas le modèle ; la feuille de route est une vue de lecture »). Ce qu'elle
# répond tient en une phrase : « qu'est-ce qui s'en vient, et qu'est-ce qui
# vient d'arriver ? »
#
# Lecture OUVERTE à tous, comme le reste de la lentille : c'est même le seul
# écran qu'on aurait envie de montrer à quelqu'un qui n'a rien demandé.
class Builder::RoadmapController < Builder::BaseController
  # Soixante jours pour « Livré » : au-delà, ce n'est plus une nouvelle, c'est
  # une archive — et les Nouveautés (ISC-1160) la racontent déjà par jour.
  FENETRE_LIVRE = 60

  def index
    @colonnes = {
      "planned" => colonne("planned"),
      "in_progress" => colonne("in_progress"),
      "delivered" => colonne("delivered").where("builder_requests.delivered_at >= ?", FENETRE_LIVRE.days.ago)
    }
    @fenetre = FENETRE_LIVRE
  end

  private

  # Triée par VOIX décroissantes dans chaque colonne : ce que le plus de gens
  # attendent arrive en haut de la colonne qui le concerne.
  def colonne(statut)
    demandes.where(builder_requests: { status: statut })
            .includes(:creator, recordable: :tags)
            .order("builder_requests.votes_count DESC, recordings.created_at DESC")
  end

  def demandes
    visible_recordings.active
                      .where(recordable_type: "BuilderRequest", bucket_id: builder_project.id)
                      .joins("INNER JOIN builder_requests ON builder_requests.id = recordings.recordable_id")
  end
end
