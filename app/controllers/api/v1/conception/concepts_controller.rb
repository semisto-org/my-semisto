module Api
  module V1
    module Conception
      # Parité interface ↔ API — les gestes posés sur la SCÈNE d'un design
      # (`{id}` est le recording du Concept) :
      #
      #   · `data_layers` — l'ancrage géographique (centre Lambert 72) ou sa
      #     correction de quelques mètres. Jumeau de `Conception::DataLayersController`.
      #   · `survey` — le dépôt d'un arpentage GPS, converti en calque de croquis
      #     de genre `track`. Jumeau de `Conception::SurveysController`.
      #   · `isolated_plant` — un sujet isolé posé sur la scène, hors de tout
      #     patch. Jumeau de `Conception::PlantMarkersController#create_isolated` :
      #     la composition vit dans `IsolatedPlantPlacement` (même numérotation,
      #     même nom d'espèce, même événement).
      class ConceptsController < BaseController
        before_action :set_concept

        def data_layers
          return unless ensure_editor!(@concept.bucket_id)

          scene = @concept.recordable
          if params[:dx_m].present? || params[:dy_m].present?
            scene.nudge_anchor!(dx_m: params[:dx_m].to_f, dy_m: params[:dy_m].to_f)
          else
            scene.anchor_and_cache_geo!(lambert_x: params.require(:lambert_x).to_f,
                                        lambert_y: params.require(:lambert_y).to_f)
          end
          broadcast!(@concept.bucket_id)
          render_recording(@concept)
        rescue ActiveRecord::RecordInvalid
          render_error("needs_calibration", :unprocessable_content)
        rescue ActiveRecord::RecordNotFound, ActionController::ParameterMissing
          raise
        rescue StandardError => e
          # Le filet est pour WalOnMap (réseau, format), comme à l'écran — jamais
          # pour la garde d'accès, qui reste un 404 (relevée ci-dessus).
          Rails.logger.warn("WalOnMap: #{e.class} #{e.message}")
          render_error("fetch_failed", :bad_gateway)
        end

        def survey
          return unless ensure_editor!(@concept.bucket_id)

          scene = @concept.recordable
          return render_error("not_anchored", :unprocessable_content) unless scene.geo_anchored?

          track = SurveyTrack.build(concept: scene, points: raw_points)
          if track.nil?
            return render_error("too_short", :unprocessable_content, min_points: SurveyTrack::MIN_POINTS)
          end

          layer = SketchLayer.new(name: survey_name, kind: "track", strokes: track.strokes)
          recording = Recording.compose!(bucket: @concept.bucket, creator: Current.user, parent: @concept,
                                         recordable: layer, title: layer.display_label)
          recording.record_event!(actor: Current.user, action: "created")
          broadcast!(@concept.bucket_id)
          render json: { id: recording.id, name: layer.name, points: track.kept,
                         dropped: track.dropped, length_m: track.length_m }, status: :created
        end

        def isolated_plant
          return unless ensure_editor!(@concept.bucket_id)

          palette_item = @concept.bucket.recordings.active
                                 .where(recordable_type: "PaletteItem", recordable_id: params.require(:palette_item_id))
                                 .first!.recordable
          recording = IsolatedPlantPlacement.new(concept_recording: @concept, palette_item: palette_item,
                                                 creator: Current.user, x: params[:x], y: params[:y]).call
          broadcast!(@concept.bucket_id)
          render_recording(recording, status: :created)
        end

        private

        def set_concept
          return if performed?

          @concept = design_recording!("Concept", params[:id])
        end

        def survey_name
          I18n.t("conceptio.editor.survey.default_name",
                 date: I18n.l(Time.current.to_date), time: I18n.l(Time.current, format: :survey))
        end

        # Le corps JSON arrive en `ActionController::Parameters` imbriqués ; le
        # modèle fait sa police sur des Hash bruts.
        def raw_points
          Array(params[:points]).map { |p| p.respond_to?(:to_unsafe_h) ? p.to_unsafe_h : p }
        end
      end
    end
  end
end
