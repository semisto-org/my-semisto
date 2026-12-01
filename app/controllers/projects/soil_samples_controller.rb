module Projects
  # 7b.4-V1.x T1 (ISC-516) — le registre des échantillons de sol. Le drapeau
  # « polluant » est la seule donnée de l'amont qui peut arrêter un projet
  # nourricier : il se voit d'un coup d'œil, sans ouvrir la ligne.
  #
  # Epic #1014 (ISC-846, Phase 2) — déplacé de `Conceptio::SoilSamplesController`
  # sous le projet : garde par appartenance au projet (ISC-844).
  class SoilSamplesController < DesignBaseController
    def create
      return unless ensure_editor!(@design.id)

      sample = SoilSample.new(
        depth_cm: params[:depth_cm].presence,
        location_label: params[:location_label].to_s,
        lab_status: SoilSample::LAB_STATUSES.include?(params[:lab_status]) ? params[:lab_status] : "pending",
        pollutant_flag: ActiveModel::Type::Boolean.new.cast(params[:pollutant_flag]) || false
      )
      Recording.compose!(bucket: @design, creator: Current.user, recordable: sample,
                         title: sample_title(sample))
      redirect_to project_analysis_path(@design, tab: "soil"), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to project_analysis_path(@design, tab: "soil"),
                  alert: t("conceptio.analysis.soil.invalid"), status: :see_other
    end

    def update
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "SoilSample").find(params[:id])
      sample = recording.recordable

      # Les deux gestes (un résultat, ou les attributs de la ligne) vivent au
      # modèle (`SoilSample#enregistrer!`), partagés avec l'API.
      sample.enregistrer!(params.permit(:result_key, :value, :lab_status, :pollutant_flag,
                                        :depth_cm, :location_label))

      respond_to do |format|
        format.json { head :no_content }
        format.html { redirect_to project_analysis_path(@design, tab: "soil"), status: :see_other }
      end
    end

    def destroy
      return unless ensure_editor!(@design.id)
      @design.recordings.active.where(recordable_type: "SoilSample").find(params[:id]).trash!
      redirect_to project_analysis_path(@design, tab: "soil"), status: :see_other
    end

    private

    def sample_title(sample)
      label = sample.location_label.presence || t("conceptio.analysis.soil.untitled")
      sample.depth_cm.present? ? "#{label} · #{sample.depth_cm} cm" : label
    end
  end
end
