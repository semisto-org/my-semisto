module Api
  module V1
    module Builder
      # ISC-1180 (#1186) — LANCER LA RÉDACTION PAR L'API.
      #
      # Même porte que l'écran (`BuilderRequest#issue_draftable?`), donc mêmes
      # refus — mais NOMMÉS, parce qu'un agent qui reçoit « non » doit savoir
      # lequel des deux « non » il a reçu : l'issue existe déjà (409, il n'y a
      # rien à faire), ou la demande n'est pas planifiée (422, il y a un pas à
      # franchir avant).
      class IssuesController < BaseController
        before_action { require_scope!(:builder) }

        def create
          recording = demande!(params[:id])
          demande = recording.recordable
          return render_error("issue_exists", :conflict, issue: demande.github_issue_number) if demande.github_issue_number.present?
          return render_error("not_planned", :unprocessable_content, status: demande.status) unless demande.status == "planned"

          BuilderIssueDraftJob.perform_later(demande.id)
          render json: { queued: true, recording_id: recording.id }
        end
      end
    end
  end
end
