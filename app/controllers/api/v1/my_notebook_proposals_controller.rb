module Api
  module V1
    # v2 : proposer un carnet, comme l'écran My Semisto
    # `MySemisto::NotebookProposalsController` : un SUJET (titre, descriptif)
    # proposé dans un hub associatif où j'adhère, puis mon document une fois le
    # sujet validé (une nouvelle version remplace la précédente), et le retrait
    # tant que la proposition n'est pas partie en mise en forme.
    #
    # Le circuit est `Notebook::Editorial` : aucune règle n'est réécrite ici.
    # Chaque geste rend la liste des carnets à jour (`MemberNotebooks`) et la
    # phrase de la v1. Refusés en prise d'identité.
    #
    #   POST   /my/notebooks/proposals                {hub_id, title, description}
    #   PATCH  /my/notebooks/proposals/:id/manuscript {manuscript: signed_id}
    #   DELETE /my/notebooks/proposals/:id
    #
    # Le document est le `signed_id` d'un envoi direct réservé par MOI pour le
    # hub de la requête (`ApiDirectUpload.blob_for!`), jamais un autre.
    class MyNotebookProposalsController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include NotebooksApi

      before_action :refuse_impersonation
      before_action :load_proposal, only: %i[manuscript destroy]

      def create
        hub = chosen_hub
        notebook = Notebook.propose(member: @notebooks.member, hub: hub, attributes: params.permit(*Notebook::EDITABLE_ATTRIBUTES))
        return render_invalid(notebook) unless notebook.persisted?

        render json: { notebooks: @notebooks.as_json, proposal_id: notebook.id, message: I18n.t("carnets.proposals.flash.sent") }, status: :created
      end

      def manuscript
        if params[:manuscript].blank?
          return render_error("manuscript_missing", :unprocessable_content, message: I18n.t("carnets.proposals.flash.manuscript_missing"))
        end

        @proposal.submit_manuscript!(ApiDirectUpload.blob_for!(params[:manuscript], **upload_owner, hub: current_hub, purpose: "notebook_manuscript"))
        render json: { notebooks: @notebooks.as_json, message: I18n.t("carnets.proposals.flash.manuscript_sent") }
      rescue Notebook::Editorial::StepRefused
        render_error("wrong_stage", :conflict, message: I18n.t("carnets.workshop.flash.stale"))
      rescue ActiveRecord::RecordInvalid
        render_invalid(@proposal)
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "manuscript")
      end

      def destroy
        return render_error("not_withdrawable", :conflict, message: I18n.t("carnets.workshop.flash.stale")) unless @proposal.withdrawable?

        @proposal.destroy!
        render json: { notebooks: @notebooks.as_json, message: I18n.t("carnets.proposals.flash.withdrawn") }
      end

      private

      def load_proposal
        return if performed?
        @proposal = @notebooks.member_proposal(params[:id])
        render_error("not_found", :not_found) unless @proposal
      end
    end
  end
end
