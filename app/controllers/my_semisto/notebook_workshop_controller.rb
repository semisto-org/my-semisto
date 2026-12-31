module MySemisto
  # 2026-10-23 — L'ATELIER DES CARNETS : là où l'équipe éditoriale fait avancer
  # les propositions des membres (`Notebook::Editorial`). Les RELECTEURS valident
  # les sujets puis les manuscrits (ou demandent une nouvelle version, ou
  # déclinent) ; le GRAPHISTE dépose le carnet mis en forme et le publie. Les
  # admins du hub y ont les deux rôles, en dernier recours.
  #   index       → les propositions en cours, par étape, avec les coordonnées
  #                 de l'auteur (pour le joindre).
  #   manuscript  → télécharger le manuscrit (l'équipe seulement).
  #   approve_topic · request_changes · approve_manuscript · decline → relecteurs.
  #   publish     → graphiste.
  class NotebookWorkshopController < BaseController
    before_action :require_asbl_member!
    before_action :require_team!
    before_action :refuse_impersonation, except: %i[index manuscript]
    before_action :set_notebook, except: :index

    def index
      # « Publier » dépose le PDF du carnet par l'envoi direct du membre (`notebook_pdf`,
      # `ApiDirectUpload::MEMBER_PURPOSES`) : l'écran React le porte pour tous les rôles.
      return if redirects_to_react_unless_former

      notebooks = Notebook.where(hub_id: team_hub_ids).where.not(proposed_by_id: nil)
                      .in_stage(Notebook::Editorial::STAGES - %w[published declined])
                      .order(:stage_changed_at, :id)
                      .includes(:proposed_by, :hub, :rich_text_description).with_attached_manuscript.to_a
      @groups = {
        review: notebooks.select(&:awaiting_review?),
        design: notebooks.select(&:awaiting_design?),
        author: notebooks.select(&:awaiting_author?)
      }
      @done = Notebook.where(hub_id: team_hub_ids).where.not(proposed_by_id: nil).in_stage(%w[published declined])
                    .order(stage_changed_at: :desc).limit(10).includes(:proposed_by).to_a
    end

    def manuscript
      return head(:not_found) unless @notebook.manuscript.attached?
      send_data @notebook.manuscript.download, filename: @notebook.manuscript.filename.to_s,
                type: @notebook.manuscript.content_type, disposition: "attachment"
    end

    def approve_topic = review { @notebook.approve_topic!(params[:note]) }
    def request_changes = review { @notebook.request_changes!(params[:note]) }
    def approve_manuscript = review { @notebook.approve_manuscript!(params[:note]) }
    def decline = review { @notebook.decline!(params[:note]) }

    def publish
      return deny unless can?(:designer)
      return back_with(alert: t("carnets.workshop.flash.pdf_required")) if params[:pdf].blank? && !@notebook.pdf.attached?

      @notebook.publish_design!(params[:pdf])
      back_with(notice: t("carnets.workshop.flash.published"))
    rescue ActiveRecord::RecordInvalid
      back_with(alert: @notebook.errors.full_messages.to_sentence)
    end

    private

    def review
      return deny unless can?(:reviewer)
      yield
      back_with(notice: t("carnets.workshop.flash.#{action_name}"))
    rescue Notebook::Editorial::StepRefused
      back_with(alert: t("carnets.workshop.flash.stale"))
    end

    def team_hub_ids = @team_hub_ids ||= NotebookTeamMember.workshop_hub_ids(current_member)
    def admin_hub_ids = @admin_hub_ids ||= NotebookTeamMember.admin_hub_ids(current_member)

    def can?(role)
      admin_hub_ids.include?(@notebook.hub_id) || NotebookTeamMember.role?(@notebook.hub, current_member, role)
    end

    def require_team!
      redirect_to my_semisto_path("/notebooks") if team_hub_ids.empty?
    end

    def set_notebook
      @notebook = Notebook.where(hub_id: team_hub_ids).where.not(proposed_by_id: nil).find_by(id: params[:id])
      head :not_found unless @notebook
    end

    def deny = back_with(alert: t("carnets.workshop.flash.not_your_role"))

    def back_with(**flash)
      redirect_to my_semisto_path("/notebooks/workshop") + (@notebook ? "#notebook-#{@notebook.id}" : ""), **flash
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/notebooks/workshop"), alert: t("carnets.impersonation_refused") if impersonating?
    end
  end
end
