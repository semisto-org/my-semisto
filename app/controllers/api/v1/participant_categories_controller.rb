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

      # 2026-12-02 : supprimer un AUTRE TARIF, jumeau de
      # `ParticipantCategoriesController#destroy` : il part à la corbeille du
      # projet (restaurable). Refusé, avec sa raison, s'il est le prix de base ou
      # s'il porte des inscriptions ou un pack : 422 `tariff_not_removable`
      # {reason (base|registrations|packs), count, message (celui de l'écran)}.
      # `DELETE /recordings/{id}` refusait aussi, mais sans dire pourquoi.
      def destroy
        recording = find_writable!("ParticipantCategory", params[:id])
        category = recording.recordable
        if (blocker = category.removal_blocker)
          reason, count = blocker
          return render_error("tariff_not_removable", :unprocessable_content, reason: reason.to_s, count: count,
                              message: I18n.t("flash.participant_categories.not_removable.#{reason}", count: count, label: category.label))
        end

        recording.trash!
        render json: { trashed: true, recording_id: recording.id,
                       message: I18n.t("flash.participant_categories.trashed", label: category.label) }
      end
    end
  end
end
