module Api
  module V1
    # v2 : l'ATELIER DES CARNETS, comme l'écran My Semisto
    # `MySemisto::NotebookWorkshopController` (`NotebookWorkshop`) : l'équipe
    # éditoriale y fait avancer les propositions des membres. Hors de l'équipe
    # (relecteur, graphiste, ou admin d'un hub) : 403 `not_in_team`.
    #
    #   GET   /my/notebooks/workshop
    #   PATCH /my/notebooks/workshop/:id/:step
    #     step ∈ approve_topic, request_changes, approve_manuscript, decline
    #            (relecteurs, avec `note`), publish (graphiste, avec `pdf`,
    #            le `signed_id` d'un envoi direct réservé par MOI pour le hub
    #            de la requête).
    #
    # Le geste d'un autre rôle : 403 `not_your_role` ; une proposition qui a
    # changé d'étape entre-temps : 409 `wrong_stage`. Les gestes sont refusés
    # en prise d'identité ; la lecture non, comme la v1.
    class MyNotebookWorkshopController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include NotebooksApi

      STEPS = { "approve_topic" => :reviewer, "request_changes" => :reviewer, "approve_manuscript" => :reviewer,
                "decline" => :reviewer, "publish" => :designer }.freeze

      before_action :load_workshop
      before_action :refuse_impersonation, only: :step

      def index
        render json: { workshop: @workshop.as_json }
      end

      def step
        step = params[:step].to_s
        return render_error("unknown_step", :unprocessable_content) unless STEPS.key?(step)

        notebook = @workshop.notebook(params[:id])
        return render_error("not_found", :not_found) unless notebook
        unless @workshop.can?(notebook, STEPS[step])
          return render_error("not_your_role", :forbidden, message: I18n.t("carnets.workshop.flash.not_your_role"))
        end

        if step == "publish"
          pdf = params[:pdf].present? ? ApiDirectUpload.blob_for!(params[:pdf], **upload_owner, hub: current_hub, purpose: "notebook_pdf") : nil
          # Les octets font foi, pas le type annoncé : la v1 refuse tout ce qui n'est pas un PDF.
          if pdf && ApiDirectUpload.sniffed_type(pdf) != "application/pdf"
            return render_error("pdf_invalid", :unprocessable_content, message: I18n.t("carnets.workshop.flash.pdf_invalid"), field: "pdf")
          end
          unless pdf || notebook.pdf.attached?
            return render_error("pdf_required", :unprocessable_content, message: I18n.t("carnets.workshop.flash.pdf_required"), field: "pdf")
          end
          notebook.publish_design!(pdf)
        else
          notebook.public_send(:"#{step}!", params[:note])
        end
        flash = step == "publish" ? "published" : step
        render json: { workshop: @workshop.as_json, message: I18n.t("carnets.workshop.flash.#{flash}") }
      rescue Notebook::Editorial::StepRefused
        render_error("wrong_stage", :conflict, message: I18n.t("carnets.workshop.flash.stale"))
      rescue ActiveRecord::RecordInvalid
        render_invalid(notebook)
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "pdf")
      end

      private

      def load_workshop
        return if performed?
        @workshop = NotebookWorkshop.new(@notebooks)
        render_error("not_in_team", :forbidden) unless @workshop.team?
      end
    end
  end
end
