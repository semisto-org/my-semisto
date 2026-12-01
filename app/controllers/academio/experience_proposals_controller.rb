module Academio
  # Semisto Experience (2026-10-07) — RETENIR ou décliner une proposition, depuis
  # la page de sa date. Retenir crée la session (projet kind academy, séance,
  # outil « Formation » au prix proposé) et décline les autres propositions de
  # la date ; chaque formateur reçoit sa réponse par email.
  class ExperienceProposalsController < InterfaceController
    self.interface_key = "academio"

    def select
      proposal = current_hub.experience_proposals.find(params[:id])
      declined = proposal.experience_slot.experience_proposals.where(status: "submitted").where.not(id: proposal.id).to_a
      activity = proposal.select!(by: Current.user)
      ([ proposal ] + declined.map(&:reload)).each { |p| ExperienceMailer.proposal_decided(p).deliver_later }
      redirect_to project_path(activity), notice: t("flash.experience_proposals.selected", title: proposal.title)
    rescue ExperienceProposal::NotSelectable => e
      redirect_to edit_academio_experience_slot_path(proposal.experience_slot),
                  alert: t("academio.experience.proposals.not_selectable.#{e.message}", default: t("academio.experience.proposals.not_selectable.not_submitted"))
    end

    # Le minimum de participants : Semisto le fixe (convention v2).
    def update
      proposal = current_hub.experience_proposals.find(params[:id])
      if proposal.update(params.require(:experience_proposal).permit(*ExperienceProposal::COORDINATION_ATTRIBUTES))
        redirect_to edit_academio_experience_slot_path(proposal.experience_slot),
                    notice: t("flash.experience_proposals.updated", title: proposal.title)
      else
        redirect_to edit_academio_experience_slot_path(proposal.experience_slot), alert: proposal.errors.full_messages.to_sentence
      end
    end

    # Annuler la session, sur décision de la coordination (convention v2, art. 7) :
    # inscriptions annulées, paiements Stripe remboursés, chacun prévenu.
    def cancel
      proposal = current_hub.experience_proposals.find(params[:id])
      return redirect_to(edit_academio_experience_slot_path(proposal.experience_slot), alert: t("academio.experience.proposals.not_cancellable")) unless proposal.cancellable?

      Experience::Cancellation.new(proposal).call
      redirect_to edit_academio_experience_slot_path(proposal.experience_slot),
                  notice: t("flash.experience_proposals.cancelled", title: proposal.title)
    end

    def decline
      proposal = current_hub.experience_proposals.find(params[:id])
      if proposal.submitted?
        proposal.update!(status: "declined", decided_at: Time.current, decided_by: Current.user)
        ExperienceMailer.proposal_decided(proposal).deliver_later
      end
      redirect_to edit_academio_experience_slot_path(proposal.experience_slot),
                  notice: t("flash.experience_proposals.declined", title: proposal.title)
    end
  end
end
