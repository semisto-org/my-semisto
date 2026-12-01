# ISC-1174 (#1186) — « RÉDIGER L'ISSUE », À LA MAIN.
#
# La rédaction part toute seule au passage à « Planifié ». Ce bouton existe pour
# les deux cas où l'automatisme ne suffit pas : une demande passée à Planifié
# avant que la boucle n'existe, et une rédaction qui a échoué (modèle
# indisponible, dépôt injoignable) et qu'on veut relancer sans ballotter la
# demande d'un statut à l'autre.
#
# Le contrôleur ne DÉCIDE rien : `issue_draftable?` vit au modèle, et l'API
# franchit exactement la même porte.
class Builder::IssuesController < Builder::BaseController
  before_action :require_builder_grant!

  def create
    recording = visible_recording!("BuilderRequest", params[:request_id])
    demande = recording.recordable
    return refuser(recording) unless demande.issue_draftable?

    BuilderIssueDraftJob.perform_later(demande.id)
    redirect_to builder_request_path(recording), notice: t("builder.github.draft_queued")
  end

  private

  def refuser(recording)
    redirect_to builder_request_path(recording), alert: t("builder.github.not_draftable")
  end
end
