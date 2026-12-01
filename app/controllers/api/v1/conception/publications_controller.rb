module Api
  module V1
    module Conception
      # Parité interface ↔ API — RETIRER la carte publique d'un design (ISC-1386).
      # Jumeau de `Conception::PublicationsController#destroy` : la ligne reste
      # (elle garde le slug et l'histoire), c'est `unpublished_at` qui éteint
      # l'adresse — la page publique répond alors 410. La publication elle-même
      # passe par `POST /recordings` (type PlanPublication).
      class PublicationsController < BaseController
        def destroy
          design = hub_design_projects.find(params[:design_id])
          return unless ensure_editor!(design.id)

          recording = active_publication_of(design) || raise(ActiveRecord::RecordNotFound)
          recording.recordable.unpublish!
          recording.record_event!(actor: Current.user, action: "unpublished",
                                  details: { "slug" => recording.recordable.slug })
          broadcast!(design.id, kind: "unpublished")
          render_recording(recording)
        end

        private

        def active_publication_of(design)
          design_recordings.active.where(bucket_id: design.id, recordable_type: "PlanPublication")
                           .preload(:recordable).to_a.select { |r| r.recordable.active? }
                           .max_by(&:created_at)
        end
      end
    end
  end
end
