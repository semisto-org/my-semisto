module MySemisto
  # 2026-10-23 — L'ATELIER DES CARNETS : là où l'équipe éditoriale fait avancer
  # les propositions des membres (`Carnet::Editorial`). Les RELECTEURS valident
  # les sujets puis les manuscrits (ou demandent une nouvelle version, ou
  # déclinent) ; le GRAPHISTE dépose le carnet mis en forme et le publie. Les
  # admins du hub y ont les deux rôles, en dernier recours.
  #   index       → les propositions en cours, par étape, avec les coordonnées
  #                 de l'auteur (pour le joindre).
  #   manuscript  → télécharger le manuscrit (l'équipe seulement).
  #   approve_topic · request_changes · approve_manuscript · decline → relecteurs.
  #   publish     → graphiste.
  class CarnetWorkshopController < BaseController
    before_action :require_asbl_member!
    before_action :require_team!
    before_action :refuse_impersonation, except: %i[index manuscript]
    before_action :set_carnet, except: :index

    def index
      # « Publier » dépose le PDF du carnet (concepteur ou admin du hub) : un envoi de
      # fichier, que la session du portail ne peut pas faire. L'atelier reste en v1 pour eux.
      return if !publie_un_pdf? && redirige_vers_react

      carnets = Carnet.where(hub_id: team_hub_ids).where.not(proposed_by_id: nil)
                      .in_stage(Carnet::Editorial::STAGES - %w[published declined])
                      .order(:stage_changed_at, :id)
                      .includes(:proposed_by, :hub, :rich_text_description).with_attached_manuscript.to_a
      @groups = {
        review: carnets.select(&:awaiting_review?),
        design: carnets.select(&:awaiting_design?),
        author: carnets.select(&:awaiting_author?)
      }
      @done = Carnet.where(hub_id: team_hub_ids).where.not(proposed_by_id: nil).in_stage(%w[published declined])
                    .order(stage_changed_at: :desc).limit(10).includes(:proposed_by).to_a
    end

    def manuscript
      return head(:not_found) unless @carnet.manuscript.attached?
      send_data @carnet.manuscript.download, filename: @carnet.manuscript.filename.to_s,
                type: @carnet.manuscript.content_type, disposition: "attachment"
    end

    def approve_topic = review { @carnet.approve_topic!(params[:note]) }
    def request_changes = review { @carnet.request_changes!(params[:note]) }
    def approve_manuscript = review { @carnet.approve_manuscript!(params[:note]) }
    def decline = review { @carnet.decline!(params[:note]) }

    def publish
      return deny unless can?(:designer)
      return back_with(alert: t("carnets.workshop.flash.pdf_required")) if params[:pdf].blank? && !@carnet.pdf.attached?

      @carnet.publish_design!(params[:pdf])
      back_with(notice: t("carnets.workshop.flash.published"))
    rescue ActiveRecord::RecordInvalid
      back_with(alert: @carnet.errors.full_messages.to_sentence)
    end

    private

    def review
      return deny unless can?(:reviewer)
      yield
      back_with(notice: t("carnets.workshop.flash.#{action_name}"))
    rescue Carnet::Editorial::StepRefused
      back_with(alert: t("carnets.workshop.flash.stale"))
    end

    def team_hub_ids = @team_hub_ids ||= CarnetTeamMember.workshop_hub_ids(current_member)
    def admin_hub_ids = @admin_hub_ids ||= CarnetTeamMember.admin_hub_ids(current_member)

    def publie_un_pdf?
      admin_hub_ids.any? || CarnetTeamMember.designers.exists?(member: current_member)
    end

    def can?(role)
      admin_hub_ids.include?(@carnet.hub_id) || CarnetTeamMember.role?(@carnet.hub, current_member, role)
    end

    def require_team!
      redirect_to my_semisto_path("/notebooks") if team_hub_ids.empty?
    end

    def set_carnet
      @carnet = Carnet.where(hub_id: team_hub_ids).where.not(proposed_by_id: nil).find_by(id: params[:id])
      head :not_found unless @carnet
    end

    def deny = back_with(alert: t("carnets.workshop.flash.not_your_role"))

    def back_with(**flash)
      redirect_to my_semisto_path("/notebooks/workshop") + (@carnet ? "#carnet-#{@carnet.id}" : ""), **flash
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/notebooks/workshop"), alert: t("carnets.impersonation_refused") if impersonating?
    end
  end
end
