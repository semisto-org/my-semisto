module Api
  module V1
    module Academio
      # Semisto Experience (2026-10-07) — les PROPOSITIONS des formateurs, et le
      # choix de la coordination, jumeaux de `::Academio::ExperienceProposalsController`.
      # Le dépôt, lui, ne passe que par le lien personnel du formateur.
      class ExperienceProposalsController < BaseController
        def index
          proposals = Current.hub.experience_proposals.includes(experience_trainer: :contact).order(:created_at)
          proposals = proposals.where(experience_slot_id: params[:experience_slot_id]) if params[:experience_slot_id].present?
          proposals = proposals.where(status: params[:status]) if params[:status].present?
          render json: { experience_proposals: proposals.map { |p| serialize(p) } }
        end

        # Retenir : crée la session (projet academy) et décline les autres
        # propositions de la date. 409 avec la raison sinon.
        def select
          proposal = find_proposal
          declined = proposal.experience_slot.experience_proposals.where(status: "submitted").where.not(id: proposal.id).to_a
          proposal.select!(by: Current.user)
          ([ proposal ] + declined.map(&:reload)).each { |p| ExperienceMailer.proposal_decided(p).deliver_later }
          render json: { experience_proposal: serialize(proposal) }
        rescue ExperienceProposal::NotSelectable => e
          render_error("proposal_#{e.message}", :conflict)
        end

        # La coordination règle le minimum de participants (convention v2).
        def update
          proposal = find_proposal
          proposal.update!(params.permit(*ExperienceProposal::COORDINATION_ATTRIBUTES))
          render json: { experience_proposal: serialize(proposal) }
        end

        # Annuler la session retenue : inscriptions annulées, Stripe remboursé,
        # chacun prévenu. Rend les paiements à rembourser à la main.
        def cancel
          proposal = find_proposal
          return render_error("proposal_not_cancellable", :conflict) unless proposal.cancellable?

          result = Experience::Cancellation.new(proposal).call
          render json: { experience_proposal: serialize(proposal.reload),
                         refunded_payment_ids: result.refunded.map(&:id), manual_payment_ids: result.manual.map(&:id),
                         failed_payment_ids: result.failed.map(&:id) }
        end

        def decline
          proposal = find_proposal
          return render_error("proposal_not_submitted", :conflict) unless proposal.submitted?

          proposal.update!(status: "declined", decided_at: Time.current, decided_by: Current.user)
          ExperienceMailer.proposal_decided(proposal).deliver_later
          render json: { experience_proposal: serialize(proposal) }
        end

        private

        def find_proposal = Current.hub.experience_proposals.find(params[:id])

        def serialize(p)
          trainer = p.experience_trainer
          {
            id: p.id, experience_slot_id: p.experience_slot_id, status: p.status,
            trainer: { id: trainer.id, contact_id: trainer.contact_id, name: trainer.name, asbl_member: trainer.asbl_member? },
            title: p.title, summary: p.summary, program: p.program, audience: p.audience, what_to_bring: p.what_to_bring,
            min_participants: p.min_participants, max_participants: p.max_participants, price_cents: p.price_cents,
            planned_costs: p.planned_costs, billing_mode: p.billing_mode, billing_name: p.billing_name, billing_number: p.billing_number,
            show_email: p.show_email, public_phone: p.public_phone,
            agreement_version: p.experience_agreement.version, agreement_accepted_at: p.agreement_accepted_at,
            project_id: p.project_id, decided_at: p.decided_at, cancelled_at: p.cancelled_at,
            below_min_alerted_at: p.below_min_alerted_at
          }
        end
      end
    end
  end
end
