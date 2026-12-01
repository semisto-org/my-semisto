module Api
  module V1
    module Builder
      # ISC-1180 (#1186) — RELANCER LA FABRICATION PAR L'API.
      #
      # `agent:needs-info` → `agent:ready`. Sans issue, il n'y a rien à
      # relancer : 422 `no_issue`, et pas un 404 — la demande existe, c'est le
      # geste qui n'a pas de sens sur elle.
      class ResumesController < BaseController
        before_action { require_scope!(:builder) }

        def create
          recording = demande!(params[:id])
          demande = recording.recordable
          return render_error("no_issue", :unprocessable_content) unless demande.resumable?

          BuilderResumeJob.perform_later(demande.id, Current.user&.id)
          render json: { queued: true, recording_id: recording.id,
                         github_issue_number: demande.github_issue_number }
        end
      end
    end
  end
end
