module Api
  module V1
    module Academio
      # Les présences : participant × séance. Poser/retirer par l'API — les
      # feuilles de présence se remplissent enfin depuis un script ou un agent.
      class AttendancesController < BaseController
        def index
          scope = Attendance.where(participant_id: hub_participants.select(:id))
          scope = scope.where(schedule_entry_id: params[:schedule_entry_id]) if params[:schedule_entry_id].present?
          scope = scope.where(participant_id: params[:participant_id]) if params[:participant_id].present?
          render json: { attendances: scope.includes(:participant).map { |a| serialize(a) } }
        end

        def create
          participant = hub_participants.find(params.require(:participant_id))
          entry = ScheduleEntry.joins("JOIN recordings r ON r.recordable_id = schedule_entries.id AND r.recordable_type = 'ScheduleEntry'")
            .joins("JOIN projects p ON p.id = r.bucket_id")
            .where(p: { id: accessible_projects.select(:id) })
            .find(params.require(:schedule_entry_id))
          attendance = Attendance.find_or_initialize_by(participant: participant, schedule_entry: entry)
          attendance.present = params[:present].nil? ? true : params[:present] == "true" || params[:present] == true
          attendance.save!
          render json: { attendance: serialize(attendance) }, status: :created
        end

        def destroy
          attendance = Attendance.where(participant_id: hub_participants.select(:id)).find(params[:id])
          attendance.destroy!
          head :no_content
        end

        private

        def serialize(attendance)
          {
            id: attendance.id,
            participant_id: attendance.participant_id,
            contact_id: attendance.participant&.contact_id,
            schedule_entry_id: attendance.schedule_entry_id,
            present: attendance.present
          }
        end
      end
    end
  end
end
