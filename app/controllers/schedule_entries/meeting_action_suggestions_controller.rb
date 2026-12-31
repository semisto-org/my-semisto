module ScheduleEntries
  # T8 Réunions (ISC-831, #997) — accepter ou écarter une action oubliée.
  #
  # Ouvert à quiconque VOIT l'événement, comme le relevé lui-même (D2) : la
  # frontière d'accès est `visible_recording!`, la même que la page. Le geste
  # vit au modèle (`MeetingActionSuggestion#accept!` / `#dismiss!`) — c'est lui
  # qui fait naître la vraie `MeetingAction`, jamais ce contrôleur.
  #
  # Réponse : 204. Le nouvel état (la suggestion qui disparaît, la ligne qui
  # rejoint le relevé) revient par les deux diffusions Turbo, chez tout le
  # monde, l'acteur compris — c'est ce qui rend le geste sûr depuis du HTML
  # diffusé, où aucun jeton CSRF ne peut être embarqué.
  class MeetingActionSuggestionsController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from MeetingActionSuggestion::AlreadyResolved, with: :already_settled_decision

    def accept
      suggestion.accept!(by: Current.user)
      head :no_content
    end

    def destroy
      suggestion.dismiss!(by: Current.user)
      head :no_content
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def suggestion = @suggestion ||= @entry.meeting_action_suggestions.find(params[:id])

    def already_settled_decision = head(:conflict)
  end
end
