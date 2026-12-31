module ScheduleEntries
  # ISC-1574→1588 — les PROPOSITIONS de points, sur la fiche de la réunion, sans
  # jamais la quitter. Déposer et retirer ; valider, reporter, supprimer.
  #
  # Les gardes vivent AU MODÈLE (`AgendaProposal`) : ce contrôleur ne fait que
  # les TRADUIRE — un POST forgé repart en 403/409/422, jamais en 500. Chaque
  # réponse rejoue la section chez l'acteur ; le modèle diffuse la même chose
  # chez les autres (même mécanique que l'ordre du jour).
  class AgendaProposalsController < ApplicationController
    before_action :require_hub
    before_action :set_entry
    before_action :set_proposal, except: :create

    rescue_from AgendaProposal::NotProposer, AgendaProposal::NotOrganizer,
                AgendaProposal::NotAuthor, AgendaItem::NotOrganizer, with: :refuser
    rescue_from AgendaProposal::EventCancelled, AgendaProposal::Closed, with: :annulee
    rescue_from ScheduleEntry::NotAMeeting, with: :pas_une_reunion

    def create
      proposal = @entry.agenda_proposals.new(proposal_params.merge(author: Current.user))
      if proposal.save
        render turbo_stream: [ stream_section, stream_formulaire(@entry.agenda_proposals.new) ]
      else
        render turbo_stream: stream_formulaire(proposal), status: :unprocessable_content
      end
    end

    # VALIDER — appelé par le contrôleur Stimulus de la section (le bouton vit
    # dans le HTML diffusé, un `button_to` y porterait un jeton faux). La
    # réponse rejoue les DEUX sections chez l'acteur : la proposition part, le
    # point arrive en fin d'ordre du jour.
    def accept
      @proposal.accept!(Current.user)
      render turbo_stream: [ stream_section, stream_odj ]
    end

    # La MODALE de report — par utilisateur : la destination dépend de ce que
    # CE lecteur voit. Elle nomme la réunion cible, ou dit pourquoi il n'y en a
    # pas (ISC-1580) et propose d'aller la planifier.
    def postponement
      organisateurs_seulement!
      @target = @entry.postpone_target(Current.user)
    end

    def postpone
      target = @proposal.postpone!(Current.user)
      render turbo_stream: [ stream_section, stream_avis(t("agenda_proposals.report_fait", title: target.recording&.title)) ]
    rescue AgendaProposal::NoNextMeeting => e
      render turbo_stream: stream_avis(e.message, alerte: true), status: :unprocessable_content
    end

    # La MODALE de confirmation — règle Michael : toute destruction se confirme.
    def deletion
      raise AgendaProposal::NotAuthor unless @proposal.removable_by?(Current.user)
    end

    def destroy
      @proposal.discard!(Current.user)
      render turbo_stream: [ stream_section, turbo_stream.update(modale_id, "") ]
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def set_proposal
      @proposal = @entry.agenda_proposals.find(params[:id])
    end

    def proposal_params
      params.require(:agenda_proposal).permit(:title, :description)
    end

    def organisateurs_seulement!
      raise AgendaProposal::NotOrganizer unless @entry.organized_by?(Current.user)
    end

    def refuser = head(:forbidden)
    def annulee = head(:conflict)
    def pas_une_reunion = head(:unprocessable_content)

    def modale_id = ActionView::RecordIdentifier.dom_id(@entry, :proposal_modal)

    def stream_section
      turbo_stream.update(
        ActionView::RecordIdentifier.dom_id(@entry, :proposals_stream),
        partial: "schedule_entries/agenda_proposals/stream", locals: { entry: @entry }
      )
    end

    def stream_odj
      turbo_stream.update(
        ActionView::RecordIdentifier.dom_id(@entry, :agenda_stream),
        partial: "schedule_entries/agenda_items/stream", locals: { entry: @entry }
      )
    end

    def stream_formulaire(proposal)
      turbo_stream.replace(
        ActionView::RecordIdentifier.dom_id(@entry, :proposal_form),
        partial: "schedule_entries/agenda_proposals/form",
        locals: { entry: @entry, recording: @recording, proposal: proposal }
      )
    end

    # L'avis qui remplace la modale une fois le geste fait (ou refusé) : il se
    # lit, puis s'efface seul — un refus reste plus longtemps qu'une réussite.
    def stream_avis(message, alerte: false)
      turbo_stream.update(modale_id, partial: "schedule_entries/agenda_proposals/avis",
                                     locals: { message: message, alerte: alerte })
    end
  end
end
