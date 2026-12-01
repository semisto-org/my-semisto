module Api
  module V1
    # T8 Réunions (ISC-831/822) — les ACTIONS OUBLIÉES suggérées par Nova, par
    # la spine : les lire, en accepter une (elle devient une vraie ligne du
    # relevé), l'écarter. Ouvert à quiconque VOIT l'événement, comme le relevé
    # lui-même (D2) — la frontière est `visible_recordings`.
    #
    # Le geste vit au modèle (`MeetingActionSuggestion#accept!` / `#dismiss!`) :
    # c'est lui qui fait naître la `MeetingAction`, et c'est lui qui refuse une
    # suggestion déjà tranchée (409 `already_resolved`).
    class MeetingActionSuggestionsController < BaseController
      before_action { require_scope!(:projecto) }

      rescue_from MeetingActionSuggestion::AlreadyResolved, with: :already_resolved

      def index
        suggestions = entry.meeting_action_suggestions
        suggestions = suggestions.pending if ActiveModel::Type::Boolean.new.cast(params[:pending])
        render json: { meeting_action_suggestions: suggestions.map { |s| serialize(s) } }
      end

      def accept
        suggestion = entry.meeting_action_suggestions.find(params[:id])
        action = suggestion.accept!(by: Current.user)
        render json: { meeting_action_suggestion: serialize(suggestion.reload), meeting_action_id: action.id }
      end

      def destroy
        entry.meeting_action_suggestions.find(params[:id]).dismiss!(by: Current.user)
        head :no_content
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def already_resolved = render_error("already_resolved", :conflict)

      def serialize(suggestion)
        {
          id: suggestion.id,
          body: suggestion.body,
          quote: suggestion.quote,
          status: suggestion.status,
          meeting_action_id: suggestion.meeting_action_id,
          resolved_by_id: suggestion.resolved_by_id,
          resolved_at: suggestion.resolved_at,
          created_at: suggestion.created_at
        }
      end
    end
  end
end
