# ISC-1179 (#1186) — « RELANCER LA FABRICATION ».
#
# Le passage `agent:needs-info` → `agent:ready` n'est JAMAIS automatique, et
# c'est le point important de cette tranche : une réponse d'auteur dit qu'une
# information est arrivée, pas que l'issue est redevenue assez complète pour
# qu'un agent y passe une nuit entière sans pouvoir demander quoi que ce soit.
# Quelqu'un lit, juge et décide — et le bouton porte une confirmation, parce
# que ce clic engage une nuit de travail.
class Builder::ResumesController < Builder::BaseController
  before_action :require_builder_grant!

  def create
    recording = visible_recording!("BuilderRequest", params[:request_id])
    demande = recording.recordable
    unless demande.resumable?
      return redirect_to builder_request_path(recording), alert: t("builder.github.not_resumable")
    end

    BuilderResumeJob.perform_later(demande.id, Current.user&.id)
    redirect_to builder_request_path(recording), notice: t("builder.github.resume_queued")
  end
end
