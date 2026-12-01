module Api
  module V1
    module Conception
      # Parité interface ↔ API — SOCLE DES GESTES DU CANVAS de l'outil
      # « Conception » d'un projet design, par jeton.
      #
      # Jumeau API de `Conception::BaseController` (web), et il ne redit rien de
      # ce que celui-ci dit. Les deux questions, dans le même ordre :
      #
      #   1. « Ce design existe-t-il pour toi ? » → le recording est résolu dans
      #      les projets que l'on COORDONNE (`Project.design_coordination_for` :
      #      membre, admin du hub, ou porteur du grant `conceptio`). Non → 404,
      #      jamais 403 : un refus qui confirme l'existence est une fuite.
      #   2. « As-tu le droit d'écrire ? » → `ConceptionWriteAccess`, la MÊME
      #      décision que l'écran, rendue ici en 403 + code machine
      #      (`coordination_read_only`). Le rôle Lecteur de session n'existe pas
      #      à l'API : un jeton n'a pas de session.
      #
      # Chaque geste diffuse sa mutation (`Concept.broadcast_change!`) : un canvas
      # ouvert à l'écran se rafraîchit quand un agent écrit, comme quand un
      # collègue écrit.
      class BaseController < Api::V1::BaseController
        before_action -> { require_scope!(:projecto) }

        private

        def hub_design_projects = Project.design_coordination_for(Current.user, Current.hub)

        def design_recordings
          Recording.in_hub(Current.hub).where(bucket_id: hub_design_projects.select(:id))
        end

        def design_recording!(type, id)
          design_recordings.active.where(recordable_type: type).find(id)
        end

        # La scène d'un design : la racine de l'outil `plan`.
        def concept_recording_of(design)
          root = design.tools.find_by(kind: "plan")&.root_recording
          raise ActiveRecord::RecordNotFound unless root&.recordable_type == "Concept"

          root
        end

        def access_for(design_id)
          ConceptionWriteAccess.new(user: Current.user, hub: Current.hub, design_id: design_id)
        end

        # Une écriture de conception : tracer, composer, caler.
        def ensure_editor!(design_id) = refuse_or_true(access_for(design_id).write_refusal)

        # Annoter et résoudre : un geste de MEMBRE (le Lecteur de session le garde,
        # le coordinateur non-membre non) — `ensure_project_member!` à l'écran.
        def ensure_project_member!(design_id)
          refuse_or_true(access_for(design_id).coordination_only? ? :coordination_read_only : nil)
        end

        def refuse_or_true(refusal)
          return true unless refusal

          render_error(refusal.to_s, :forbidden)
          false
        end

        def broadcast!(design_id, **options) = Concept.broadcast_change!(design_id, **options)

        def render_recording(recording, status: :ok)
          render json: RecordingResource.new(recording.reload).serialize, status: status
        end
      end
    end
  end
end
