# Phase 7 — la racine de Planto est son tableau de bord (ISC-800) : l'état de
# complétude du catalogue et les critères où il se tait, chacun menant au
# tableur des espèces pré-filtré sur « ce critère est inconnu ». Les tableurs
# restent à un clic (pastilles).
class Planto::HomeController < Planto::BaseController
  def index
    @stats = Plant::Knowledge.catalog_stats
    # ISC-807 — les genres où une heure de travail rapporte le plus.
    @workbench = Plant::Knowledge.genus_workbench
    # ISC-802 — le fil des dernières contributions : la base est un travail
    # d'équipe, et voir qui documente quoi est ce qui donne envie d'y retourner.
    @recent_events = Event.where("action LIKE 'planto.%'")
                          .includes(:actor, :target).recent.limit(15)
  end
end
