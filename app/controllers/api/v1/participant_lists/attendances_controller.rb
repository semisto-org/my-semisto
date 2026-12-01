module Api
  module V1
    module ParticipantLists
      # Parité — UNE CELLULE de la matrice des présences, jumelle de
      # `ParticipantLists::AttendancesController#toggle` : nouvelle → présent ;
      # sinon bascule présent ⇄ absent (`Attendance.toggle!`).
      #
      # `POST /academio/attendances` pose un état EXPLICITE, mais derrière le
      # grant `academio` ; la matrice de l'outil Formation, elle, est ouverte aux
      # membres du projet sans grant (ISC-838). Les deux identifiants sont ceux
      # des RECORDINGS (séance et inscription), comme à l'écran, et sont re-scopés
      # à CETTE activité.
      class AttendancesController < TrainingToolController
        def toggle
          list = find_list!(params[:participant_list_id], academy_only: true)
          entry = in_activity!(list.bucket, "ScheduleEntry", params.require(:schedule_entry_recording_id)).recordable
          participant = in_activity!(list.bucket, "Participant", params.require(:participant_recording_id)).recordable

          attendance = Attendance.toggle!(schedule_entry: entry, participant: participant)
          render json: {
            attendance: {
              id: attendance.id, participant_id: participant.id, schedule_entry_id: entry.id,
              present: attendance.present
            }
          }
        end
      end
    end
  end
end
