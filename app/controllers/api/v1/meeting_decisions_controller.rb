module Api
  module V1
    # Les décisions d'une réunion (Michael, 2026-12-17) par l'API, nestées sous
    # le recording de l'événement comme le relevé d'actions : la frontière de
    # lecture est la visibilité de ce recording, celle d'écriture l'appartenance
    # au projet (`ProjectWriteGuarded`, 403 read_only_project).
    class MeetingDecisionsController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        render json: { meeting_decisions: entry.meeting_decisions.includes(:created_by, :owner, :pole).map { |d| serialize(d) } }
      end

      def create
        decision = entry.register_decisions.create!(decision_params.merge(created_by: Current.user))
        render json: { meeting_decision: serialize(decision) }, status: :created
      end

      def update
        decision = entry.register_decisions.find(params[:id])
        decision.update!(decision_params)
        render json: { meeting_decision: serialize(decision) }
      end

      def destroy
        entry.register_decisions.find(params[:id]).destroy!
        head :no_content
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      # `minutes_line` : la ligne du compte rendu dont la décision est tirée, pour
      # qu'elle ne revienne pas à côté. `dismissed` : ce n'est pas une décision.
      def decision_params
        attrs = params.permit(:subject, :outcome, :owner_id, :pole_id, :minutes_line).to_h
        attrs[:dismissed_at] = (Time.current if ActiveModel::Type::Boolean.new.cast(params[:dismissed])) if params.key?(:dismissed)
        # On ne remplace que par une décision que la personne voit (404 sinon).
        if params.key?(:superseded_by_id)
          attrs[:superseded_by] = params[:superseded_by_id].presence &&
                                  MeetingDecision.visible_to(Current.user, current_hub).find(params[:superseded_by_id])
        end
        attrs
      end

      def serialize(decision)
        {
          id: decision.id,
          subject: decision.subject,
          outcome: decision.outcome,
          owner_id: decision.owner_id,
          pole_id: decision.pole_id,
          superseded_by_id: decision.superseded_by_id,
          dismissed: decision.dismissed?,
          created_by_id: decision.created_by_id,
          created_by: decision.created_by&.display_name,
          position: decision.position,
          created_at: decision.created_at,
          updated_at: decision.updated_at
        }
      end
    end
  end
end
