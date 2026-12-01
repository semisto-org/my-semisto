module Api
  module V1
    module Projects
      # Parité interface ↔ API — LES ÉCRITURES DE L'AMONT ET DU SUIVI d'un design,
      # par jeton. Chaque action est la jumelle d'un contrôleur web de
      # `Projects::` (même porte, `Projects::DesignBaseController`, même garde
      # `ensure_editor!`) et appelle la MÊME méthode de modèle :
      #
      #   · `follow_up`       — la date de plantation réelle (ISC-534),
      #                         `Projects::FollowUpsController#update` ;
      #   · `plant_record`    — statut, santé et notes d'une plante du registre,
      #                         `PlantRecord#suivre!` (FollowUpEntriesController) ;
      #   · `interview`       — une réponse de l'entrevue, ou ses notes (ISC-514),
      #                         `Interview#write_answer` ;
      #   · `site_analysis`   — un champ de l'analyse de site, ou l'accès à l'eau
      #                         (ISC-512), `SiteAnalysis#write_field` ;
      #   · `toggle_methodology` / `methodology_notes` — la trame Semisto (ISC-513),
      #                         `MethodologyItem.cocher!` ;
      #   · `soil_sample`     — une ligne du registre des sols (ISC-516),
      #                         `SoilSample#enregistrer!`.
      #
      # Les créations et les retraits de ces fiches passent par la spine
      # (`POST/DELETE /recordings`) : ce contrôleur ne couvre que ce que
      # `PATCH /recordings/{id}` ne sait pas écrire.
      class DesignRecordsController < DesignBaseController
        def follow_up
          return unless ensure_editor!

          @design.update!(design_planted_on: params[:design_planted_on].presence)
          render_design
        end

        def plant_record
          return unless ensure_editor!

          recording = design_recording!("PlantRecord", params[:id])
          recording.recordable.suivre!(params.permit(:status, :health_score, :notes))
          render_recording(recording)
        end

        def interview
          return unless ensure_editor!

          recording = singleton!("Interview")
          interview = recording.recordable
          if params.key?(:notes)
            interview.update!(notes: params[:notes].to_s)
          else
            interview.write_answer(params.require(:question), params[:value])
          end
          render json: { answered_count: interview.answered_count, total: Interview::QUESTIONS.size,
                         recording_id: recording.id }
        end

        def site_analysis
          return unless ensure_editor!

          recording = singleton!("SiteAnalysis")
          analysis = recording.recordable
          if params[:water_access].present?
            analysis.update!(water_access: ActiveModel::Type::Boolean.new.cast(params[:water_access]))
          else
            value = params[:value]
            analysis.write_field(params.require(:section), params.require(:field),
                                 value.is_a?(Array) ? value : value.to_s)
          end
          render json: { completion_percent: analysis.completion_percent, recording_id: recording.id }
        end

        def toggle_methodology
          return unless ensure_editor!

          node_key = params.require(:node_key).to_s
          unless DesignMethodology.valid_node_key?(node_key)
            return render_error("node_key_unknown", :unprocessable_content, node_key: node_key)
          end

          recording = MethodologyItem.cocher!(design: @design, node_key: node_key, creator: Current.user)
          render_recording(recording)
        end

        def methodology_notes
          return unless ensure_editor!

          recording = design_recording!("MethodologyItem", params[:id])
          recording.recordable.update!(notes: params[:notes].to_s)
          render_recording(recording)
        end

        def soil_sample
          return unless ensure_editor!

          recording = design_recording!("SoilSample", params[:id])
          recording.recordable.enregistrer!(params.permit(:result_key, :value, :lab_status, :pollutant_flag,
                                                          :depth_cm, :location_label))
          render_recording(recording)
        end

        private

        def design_recording!(type, id) = @design.recordings.active.where(recordable_type: type).find(id)

        # L'analyse et l'entrevue sont des singletons par projet : la plus ancienne
        # fait foi, comme à l'écran.
        def singleton!(type) = @design.recordings.active.where(recordable_type: type).order(:id).first!

        def render_recording(recording)
          render json: RecordingResource.new(recording.reload).serialize
        end
      end
    end
  end
end
