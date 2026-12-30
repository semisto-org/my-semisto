module ParticipantLists
  # LA SOUS-PAGE « PRÉSENCES » DE L'OUTIL FORMATION (epic #1013, phase 2 ; ISC-841).
  #
  # Il n'existait pas une matrice de présences mais DEUX. L'une, compacte, vivait
  # au bas de `participant_lists#show` : un `button_to` par cellule vers un
  # `AttendancesController` de la racine, et un rechargement complet de la page à
  # chaque case cochée. L'autre, dans la lentille Academio, basculait en Turbo
  # Stream et affichait la légende à trois états — présent, absent, non renseigné —
  # que la première ne savait pas dire (elle confondait « absent » et « pas encore
  # saisi » sous le même point gris). Deux écrans pour un geste, deux codes à
  # corriger, et le meilleur des deux était de l'autre côté d'une frontière de shell.
  #
  # Il n'en reste qu'une : celle-ci. Elle garde la bascule Turbo Stream et la
  # légende, et rend désormais dans le shell Projecto, sœur du Bilan, des Documents
  # et des Emails.
  #
  # AUCUN nouveau modèle : pure UI sur Participant × ScheduleEntry × Attendance.
  #
  # La garde est celle de la spine — `visible_recording!` : appartenance au projet,
  # isolation de hub, un 404 (jamais un 403) pour tout le reste. Aucun
  # `InterfaceGrant` sur ce chemin (ISC-838).
  class AttendancesController < ApplicationController
    include VersEcranReact

    before_action :require_hub
    before_action :set_list

    # La grille : lignes = participants de la formation, colonnes = séances datées
    # en ordre chronologique.
    def show
      vers_ecran_react(@list, "attendance")
    end

    # Une cellule. Nouvelle → présent ; sinon bascule présent ⇄ absent. On ne
    # re-rend QUE la case (Turbo Stream), jamais la page.
    def toggle
      entry = session_recording(params[:schedule_entry_recording_id]).recordable
      participant = participant_recording(params[:participant_recording_id]).recordable

      @attendance = Attendance.toggle!(schedule_entry: entry, participant: participant)

      @schedule_entry_recording_id = params[:schedule_entry_recording_id]
      @participant_recording_id = params[:participant_recording_id]

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to participant_list_attendance_path(@list) }
      end
    end

    private

    # La page de l'outil, et son projet. Un outil `participant_list` posé sur un
    # cercle n'a pas de présences de FORMATION : la sous-page n'existe que pour une
    # activité `kind: academy`.
    def set_list
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
    end

    # Une seule séance/participant à basculer — re-scopés hub ET activité (anti-fuite).
    def session_recording(id)
      visible_recordings.active
                        .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id).find(id)
    end

    def participant_recording(id)
      visible_recordings.active
                        .where(recordable_type: "Participant", bucket_id: @activity.id).find(id)
    end
  end
end
