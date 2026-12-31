module ParticipantLists
  # LE MODE « JOUR J » D'UNE SESSION (refonte, étape 6 — 2026-10-16 ; design
  # « Périmètre de Terranova », écran 3, inspiré du contrôle d'entrée de Pretix
  # et du mode accueil de Luma).
  #
  # Le matin d'une séance, la personne qui accueille n'a que son téléphone : elle
  # coche les arrivées d'un pouce, lit les remarques de chacun·e (un régime, une
  # allergie), joint les formateur·rices et écrit au groupe. Aucun modèle de
  # plus : ce sont les Attendance de la matrice des présences, une ligne cochée
  # ici est cochée là-bas.
  #
  # La séance montrée est celle du jour, sinon la prochaine, sinon la dernière ;
  # `?seance=` en choisit une autre. Porte Projecto, gardée par la visibilité du
  # recording — aucun grant.
  class DayOfController < ApplicationController
    include ToReactScreen

    before_action :require_hub
    before_action :set_session

    def show
      to_react_screen(@list, "day-of", garder: %i[seance])
    end

    # Une arrivée : pas encore pointé·e → présent·e ; sinon bascule. On ne
    # re-rend que la ligne et le compteur (Turbo Stream).
    def toggle
      return head :forbidden if lecture_seule?(@list)

      @class_session = class_session_recordings.find(params[:seance])
      participant = participant_recordings.find(params[:participant]).recordable
      Attendance.toggle!(schedule_entry: @class_session.recordable, participant: participant)
      load_people
      @rec = @people.find { |rec| rec.recordable_id == participant.id }

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to participant_list_day_of_path(@list, seance: @class_session.id) }
      end
    end

    private

    def set_session
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?

      @reading = lecture_seule?(@list)
    end

    def class_session_recordings
      visible_recordings.active.without_cancelled_events
                        .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                        .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                        .where("se.starts_at IS NOT NULL")
                        .order(Arel.sql("se.starts_at ASC"))
                        .preload(:recordable)
    end

    # Les inscrit·es qui ont une place (la liste d'attente ne vient pas).
    def participant_recordings
      visible_recordings.active
                        .where(recordable_type: "Participant", bucket_id: @activity.id)
                        .joins("JOIN participants p ON p.id = recordings.recordable_id")
                        .where(p: { status: Academio::SeatCounts::ENROLLED_STATUSES })
    end

    def load_people
      @people = participant_recordings.preload(recordable: :contact).to_a
                                      .sort_by { |rec| rec.recordable.contact.display_name.to_s.downcase }
      @attendance = if @class_session
        Attendance.where(schedule_entry_id: @class_session.recordable_id, participant_id: @people.map(&:recordable_id))
                  .index_by(&:participant_id)
      else
        {}
      end
      @arrived = @attendance.values.count(&:present)
      @facilitators = @activity.facilitators.to_a
    end
  end
end
