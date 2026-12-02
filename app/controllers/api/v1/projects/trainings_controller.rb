module Api
  module V1
    module Projects
      # Parité — les RÉGLAGES DE LA FORMATION d'un projet `kind: academy`, jumeaux
      # de `TrainingsController` (ISC-837/838) : les écrire (même liste,
      # `Project::TRAINING_SETTINGS`) et appliquer le gabarit du type
      # (`Project#apply_template!`, additif et idempotent).
      #
      # Même garde que l'écran : `accessible_projects` — l'appartenance au projet,
      # sans grant. Un non-membre d'un projet `invite_only` et un projet d'un autre
      # hub tombent en 404.
      class TrainingsController < Api::V1::BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_activity

        def update
          @activity.update_training!(params.permit(*Project::TRAINING_SETTINGS, *ParticipantList::BASE_PRICE_FIELDS),
                                     creator: Current.user)
          render json: { training: serialize }
        end

        def apply_template
          applied = @activity.apply_template!(creator: Current.user)
          render json: { applied: applied, training: serialize }
        end

        # « Supprimer la session » (jumeau de `TrainingsController#trash`) : la
        # session part à la corbeille du hub, restaurable depuis l'Adminland.
        # Mêmes refus que l'écran, nommés : admins du hub seulement
        # (`admins_only`), et jamais une session qui a des inscrit·es
        # (`has_participants`) : celle-là s'annule.
        def trash
          return render_error("admins_only", :forbidden) unless Current.user.memberships.find_by(hub_id: Current.hub.id)&.admin?

          count = @activity.academy_participants_count
          return render_error("has_participants", :unprocessable_content, count: count) if count.positive?

          @activity.trash!
          render json: { trashed: true, project_id: @activity.id }
        end

        private

        def set_activity
          return if performed?

          @activity = accessible_projects.active.where(kind: "academy", is_template: false).find(params[:project_id])
        end

        def serialize
          a = @activity.reload
          base = a.base_tariff
          {
            project_id: a.id, name: a.name, academy_status: a.academy_status,
            training_type_id: a.training_type_id, training_location_id: a.training_location_id,
            # Le prix de base EST le premier tarif de la formation (ParticipantList#base_category).
            price_cents: base&.price_cents.to_i, deposit_cents: base&.deposit_cents.to_i,
            price_label: base&.label, vat_rate: a.vat_rate,
            max_participants: a.max_participants, registration_mode: a.registration_mode,
            requires_accommodation: a.requires_accommodation,
            share_participant_directory: a.share_participant_directory,
            checklist: a.checklist, coordinator_note: a.coordinator_note,
            activity_feedback: a.activity_feedback, photo_album_url: a.photo_album_url,
            documents_sent: a.documents_sent, expenses_received: a.expenses_received,
            facilitator_ids: a.facilitator_ids_du_hub, access_contact_ids: a.access_contact_ids_du_hub
          }
        end
      end
    end
  end
end
