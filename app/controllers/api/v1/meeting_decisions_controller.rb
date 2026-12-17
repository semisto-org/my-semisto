module Api
  module V1
    # Les décisions d'une réunion (Michael, 2026-12-17) par l'API, nestées sous
    # le recording de l'événement comme le relevé d'actions : la frontière de
    # lecture est la visibilité de ce recording, celle d'écriture l'appartenance
    # au projet (`ProjectWriteGuarded`, 403 read_only_project).
    class MeetingDecisionsController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        render json: { meeting_decisions: entry.meeting_decisions.includes(:created_by).map { |d| serialize(d) } }
      end

      def create
        decision = entry.meeting_decisions.create!(decision_params.merge(created_by: Current.user))
        render json: { meeting_decision: serialize(decision) }, status: :created
      end

      def update
        decision = entry.meeting_decisions.find(params[:id])
        decision.update!(decision_params)
        render json: { meeting_decision: serialize(decision) }
      end

      def destroy
        entry.meeting_decisions.find(params[:id]).destroy!
        head :no_content
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def decision_params = params.permit(:subject, :outcome)

      def serialize(decision)
        {
          id: decision.id,
          subject: decision.subject,
          outcome: decision.outcome,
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
