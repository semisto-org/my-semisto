module Api
  module V1
    # Parité — corriger un TARIF existant (libellé, prix, acompte, quota), jumeau
    # de `ParticipantCategoriesController#update`. `:id` est l'id du RECORDING du
    # tarif, comme partout où la spine porte l'accès. On n'écrit que ce qui est
    # envoyé (`ParticipantCategory#update_tariff!`, #975) : corriger le libellé
    # n'efface jamais l'acompte.
    class ParticipantCategoriesController < TrainingToolController
      def self.serialize(recording)
        category = recording.recordable
        {
          recording_id: recording.id, id: category.id, label: category.label,
          price_cents: category.price_cents, deposit_cents: category.deposit_cents,
          quota: category.quota, participant_list_recording_id: recording.parent_id
        }
      end

      def update
        recording = find_writable!("ParticipantCategory", params[:id])
        recording.recordable.update_tariff!(params.permit(*ParticipantCategory::TARIFF_FIELDS))
        render json: { participant_category: self.class.serialize(recording.reload) }
      end
    end
  end
end
