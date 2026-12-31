module Api
  module V1
    module Academio
      # Parité interface ↔ API (2026-10-05) — l'ADMINISTRATION des types d'activité
      # du hub, jumelle de `::Academio::TypesController`. La lecture reste
      # `GET /academio/types` (`ReferentialsController`).
      #
      # Même garde que l'écran : le grant `academio` (scope du jeton ∩ droit réel),
      # rien de plus — l'écran n'exige pas d'être admin. Même liste de champs
      # (`TrainingType::EDITABLE_ATTRIBUTES`), mêmes writers du modèle pour les
      # blocs texte du gabarit. Supprimer un type le DÉTACHE des activités qui le
      # portent (`dependent: :nullify`), comme à l'écran.
      class TypesController < BaseController
        # Les notes gardent leurs fichiers joints (l'éditeur de l'écran) : gardés,
        # neufs (envoi direct) ou retirés, comme un message de projet.
        rescue_from ApiDirectUpload::Refused do |e|
          render_error(e.code, :unprocessable_content, field: "notes")
        end

        def create
          type = Current.hub.training_types.create!(type_params)
          render json: { type: serialize(type) }, status: :created
        end

        def update
          type = find_type
          require_readable_body!("notes_not_editable", "notes", params.key?(:notes), type.notes)
          type.update!(type_params(type))
          render json: { type: serialize(type) }
        end

        def destroy
          return head(:no_content) if find_type.destroy

          # Semisto Experience : un type qui porte des créneaux ne se supprime pas.
          render_error("training_type_has_experience_slots", :conflict)
        end

        private

        def find_type = Current.hub.training_types.find(params[:id])

        def type_params(type = nil)
          attributes = params.permit(*TrainingType::EDITABLE_ATTRIBUTES)
          if attributes[:notes].present?
            attributes[:notes] = RichBodyWithAttachments.resolve(attributes[:notes].to_s, user: Current.user, hub: Current.hub,
                                                              existing: RichBodyWithAttachments.sgids_of(type&.notes))
          end
          attributes
        end

        def serialize(type)
          {
            id: type.id, name: type.name, description: type.description, color: type.color,
            website_url: type.website_url, notes: RichHtml.sanitized_html(type.notes), experience: type.experience,
            registration_question: type.registration_question,
            registration_question_required: type.registration_question_required,
            default_categories: type.default_categories, default_packs: type.default_packs,
            trainer_ids: type.hub_trainer_ids, email_settings: type.email_settings
          }
        end
      end
    end
  end
end
