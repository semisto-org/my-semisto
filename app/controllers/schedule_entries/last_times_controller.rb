module ScheduleEntries
  # T6 Réunions (ISC-810/817, #997) — « La dernière fois », côté écran.
  #
  # Trois gestes, aucun ne quitte la page (D14) :
  #   • `person` — le DÉTAIL par personne, chargé paresseusement dans une frame
  #     par utilisateur puis ouvert en modale (patron de la promotion T5) ;
  #   • `carry` — la REPRISE d'une action restée ouverte : elle redevient une
  #     ligne vivante du relevé d'aujourd'hui, sa provenance gardée ;
  #   • `carry_all` — le même geste pour tout ce qui reste, en une fois.
  #
  # Aucune garde ici : la frontière d'accès est `visible_recording!`, la même
  # que la page, et les règles de la reprise (édition précédente TELLE QUE CE
  # LECTEUR LA VOIT, action non soldée) vivent au MODÈLE — ce contrôleur les
  # TRADUIT en refus lisibles, jamais ne les réécrit.
  class LastTimesController < ApplicationController
    before_action :require_hub
    before_action :set_entry
    before_action :set_recap

    rescue_from MeetingAction::NotPreviousEdition, with: :outside_edition
    rescue_from MeetingAction::AlreadySettled, with: :already_settled

    def person
      @person = User.find_by(id: params[:user_id])
      # Une personne sans action dans l'édition précédente n'a pas de détail à
      # montrer : mieux vaut ne rien ouvrir qu'ouvrir une modale vide.
      head :not_found and return if @person.nil? || @recap.actions_for(@person).empty?

      @person_actions = @recap.actions_for(@person)
    end

    def carry
      source = @recap.actions.find { |a| a.id == params[:action_id].to_i }
      raise MeetingAction::NotPreviousEdition if source.nil?

      source.carry_forward!(to: @entry, by: Current.user)
      replay
    end

    def carry_all
      @recap.carry_all!(by: Current.user)
      replay
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def set_recap
      @recap = MeetingRecap.for(entry: @entry, viewer: Current.user)
      head :not_found if @recap.nil?
    end

    # Deux cibles rejouées, et deux seulement : l'encart (« Reprendre » bascule
    # en « Reprise ») et le relevé d'aujourd'hui. Les AUTRES lecteurs reçoivent
    # la liste par la diffusion du modèle (D6) — cette réponse-ci n'est que
    # l'écho immédiat pour celui qui a cliqué. `update` et pas `replace` pour
    # l'encart : `_body` ne ré-émet pas le div porteur de son id (leçon T2).
    #
    # #1113 — le relevé, lui, se rejoue EN ENTIER (`replace` de la section, qui
    # ré-émet ses ids). Avant la réunion il arrive REPLIÉ tant qu'il est vide, et
    # la reprise est précisément le geste qui le remplit : ne rejouer que la
    # liste laisserait l'action reprise sous le pli — présente dans le DOM,
    # calculée invisible. Attrapé par `last_time_test`.
    def replay
      @recap = MeetingRecap.for(entry: @entry, viewer: Current.user)
      render turbo_stream: [
        turbo_stream.update(view_context.dom_id(@entry, :last_time_body),
                            partial: "schedule_entries/last_times/body",
                            locals: { entry: @entry, recording: @recording, recap: @recap }),
        turbo_stream.replace(view_context.dom_id(@entry, :meeting_actions_section),
                             partial: "schedule_entries/meeting_actions/section",
                             locals: { entry: @entry, recording: @recording })
      ]
    end

    def outside_edition
      redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.carry_off_limits")
    end

    def already_settled
      redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.carry_already_settled")
    end
  end
end
