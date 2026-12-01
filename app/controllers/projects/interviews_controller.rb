module Projects
  # 7b.4-V1.x T1 (ISC-514) — l'entrevue du porteur : une réponse à la fois, en
  # autosave, comme l'analyse de site.
  #
  # Epic #1014 (ISC-846, Phase 2) — déplacé de `Conceptio::InterviewsController`
  # sous le projet : garde par appartenance au projet (ISC-844).
  class InterviewsController < DesignBaseController
    def update
      return unless ensure_editor!(@design.id)

      recording = @design.recordings.active.where(recordable_type: "Interview").order(:id).first!
      interview = recording.recordable

      if params[:notes]
        interview.update!(notes: params[:notes].to_s)
      else
        interview.write_answer(params[:question], params[:value])
      end

      respond_to do |format|
        format.json do
          render json: { answered_count: interview.answered_count,
                         answered_label: t("conceptio.analysis.interview.answered",
                                           count: interview.answered_count, total: Interview::QUESTIONS.size) }
        end
        format.html { redirect_to project_analysis_path(@design, tab: "interview"), status: :see_other }
      end
    end
  end
end
