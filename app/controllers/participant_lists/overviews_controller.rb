module ParticipantLists
  # L'ONGLET « APERÇU » D'UNE SESSION (refonte, étape 6 — 2026-10-16).
  #
  # Le premier onglet de la session (design « Périmètre de Terranova », écran 2,
  # inspiré de Luma) : la fiche de la session, chaque champ modifiable sur place
  # comme Mohammad le demandait, les séances, la note du coordinateur, et les
  # e-mails qui partiront tout seuls.
  #
  # LECTURE ICI, ÉCRITURE AILLEURS : chaque champ de la fiche écrit par la porte
  # qui existe déjà, `TrainingsController#update`, avec `retour=apercu` pour
  # revenir ici. Il n'y a pas deux chemins pour modifier une session.
  #
  # Porte Projecto, gardée par la visibilité du recording — aucun grant.
  class OverviewsController < ApplicationController
    before_action :require_hub

    def show
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?

      @header = Academio::SessionHeader.new(@list)
      # Toutes les séances, annulées comprises : elles se lisent barrées dans la
      # liste, comme dans le Calendrier.
      @sessions = visible_recordings.active
                                    .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                                    .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                                    .where("se.starts_at IS NOT NULL")
                                    .order(Arel.sql("se.starts_at ASC"))
                                    .preload(:recordable)
                                    .to_a
      @schedule_root = @activity.tools.find_by(kind: "schedule")&.root_recording

      @lecture = lecture_seule?(@list)
      load_referentials unless @lecture
    end

    private

    # Les listes des champs à choix, comme dans les Réglages de la formation.
    def load_referentials
      @training_types = current_hub.training_types.order(:name)
      @training_locations = current_hub.training_locations.order(:name)
      @facilitator_candidates = Contact.animateurs_proposables(current_hub, @activity.facilitator_ids)
    end
  end
end
