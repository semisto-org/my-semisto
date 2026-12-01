module Conceptio
  # Écran « Demandes » — le triage du pipeline design. La liste des designs
  # mélangeait demandes et projets en cours sous les mêmes cartes : un designer
  # qui ouvrait la lentille ne voyait ni ce qui attendait un geste, ni depuis
  # combien de temps. Cette page ne montre QUE les phases Réception / Offre, et
  # pour chaque demande les trois informations que l'équipe tenait dans Notion :
  # depuis quand elle attend, où en est l'offre, et quelle est la prochaine
  # étape. Aucun nouveau modèle : mêmes projets, mêmes devis, même spine.
  class RequestsController < BaseController
    def index
      # Les plus anciennes d'abord : une demande qui attend depuis trois mois
      # doit se voir AVANT celle d'hier.
      @requests = hub_design_projects.design_requests
                                     .includes(:pole, :members, project_holders: :contact)
                                     .to_a.sort_by(&:design_received_date)
      @by_phase = @requests.group_by { |d| d.design_phase.presence || "reception" }
      ids = @requests.map(&:id)
      # Le dernier devis de chaque demande (la version la plus récente) — c'est
      # lui qui dit le statut de l'offre.
      @latest_quotes = design_recordings.active
                                         .where(recordable_type: "Quote", bucket_id: ids)
                                         .preload(:recordable)
                                         .group_by(&:bucket_id)
                                         .transform_values { |list| list.max_by { |r| r.recordable.version }.recordable }
      @projects_count = hub_design_projects.design_in_progress.count
      # #1061 (ISC-959) — les demandes classées sans suite, accessibles EN UN
      # GESTE depuis le triage : c'est l'endroit où l'information conservée se
      # lit. Les plus récemment classées d'abord — c'est celle d'hier qu'on
      # reprend, pas celle d'il y a deux ans.
      @dropped = hub_dropped_designs.includes(project_holders: :contact)
                                    .order(design_closed_on: :desc, id: :desc).to_a
    end
  end
end
