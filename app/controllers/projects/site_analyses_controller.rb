module Projects
  # 7b.4-V1.x T1 (ISC-512) — l'écriture de l'analyse de site : un champ à la
  # fois, en autosave JSON. L'écriture est PARTIELLE par construction (le modèle
  # fusionne) : saisir dans « Sol » ne peut pas effacer « Climat ».
  #
  # Epic #1014 (ISC-846, Phase 2) — déplacé de `Conceptio::SiteAnalysesController`
  # sous le projet : garde par appartenance au projet (ISC-844), rôle de session
  # Lecteur inchangé (`ensure_editor!`).
  class SiteAnalysesController < DesignBaseController
    def update
      return unless ensure_editor!(@design.id)

      recording = @design.recordings.active.where(recordable_type: "SiteAnalysis").order(:id).first!
      analysis = recording.recordable

      if params[:water_access].present?
        analysis.update!(water_access: ActiveModel::Type::Boolean.new.cast(params[:water_access]))
      else
        analysis.write_field(params[:section], params[:field], field_value)
      end

      respond_to do |format|
        format.json do
          # La réponse porte AUSSI le compteur de la section touchée : le rail de
          # gauche est le seul endroit qui dise au designer où il en est dans la
          # section qu'il remplit, et il restait figé jusqu'au rechargement.
          section = params[:section].presence
          filled = section && SiteAnalysisSections.filled_count(section, analysis.section(section))
          render json: { completion_percent: analysis.completion_percent,
                         completion_label: t("conceptio.analysis.completion", percent: analysis.completion_percent),
                         section: section,
                         section_filled: filled&.positive?,
                         section_count_label: section && "#{filled}/#{SiteAnalysisSections.fields_for(section).size}" }
        end
        format.html { redirect_to project_analysis_path(@design, section: params[:section]), status: :see_other }
      end
    end

    private

    # Les cases à cocher arrivent en tableau (zonage) ; le texte, en chaîne.
    def field_value
      raw = params[:value]
      raw.is_a?(Array) ? raw : raw.to_s
    end
  end
end
