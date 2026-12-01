module Projects
  # 7b.4-V1.x T1 (ISC-515) — les notes prises sur le terrain. Les coordonnées
  # arrivent du navigateur (géolocalisation) ou à la main ; une note sans
  # coordonnées reste une note valide (on ne perd pas une observation parce que
  # le GPS n'a pas accroché) — elle est simplement absente du plan.
  #
  # Epic #1014 (ISC-846, Phase 2) — déplacé de
  # `Conceptio::ObservationNotesController` sous le projet : garde par
  # appartenance au projet (ISC-844).
  class ObservationNotesController < DesignBaseController
    def create
      return unless ensure_editor!(@design.id)

      note = ObservationNote.new(
        body: params[:body].to_s,
        captured_at: params[:captured_at].presence || Time.current,
        latitude: params[:latitude].presence,
        longitude: params[:longitude].presence
      )
      recording = Recording.compose!(bucket: @design, creator: Current.user, recordable: note,
                                     title: note.body.to_s.truncate(60))
      redirect_to project_analysis_path(@design, tab: "observations", note: recording.id), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to project_analysis_path(@design, tab: "observations"),
                  alert: t("conceptio.analysis.observations.invalid"), status: :see_other
    end

    def destroy
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "ObservationNote").find(params[:id])
      recording.trash!
      redirect_to project_analysis_path(@design, tab: "observations"), status: :see_other
    end
  end
end
