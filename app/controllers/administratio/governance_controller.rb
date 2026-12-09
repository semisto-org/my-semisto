# Administratio — la GOUVERNANCE d'une structure (audit comptable 2026-10-20,
# priorité 4) : ce que le CSA demande à une ASBL de tenir à côté de ses comptes.
# Le conseil d'administration (mandats, publication au Moniteur), le registre
# UBO (confirmation annuelle) et le registre des membres (PDF). Les gestes qui
# engagent l'association sont réservés aux admins du hub.
class Administratio::GovernanceController < Administratio::BaseController
  before_action :set_structure
  before_action :require_hub_admin!, only: :confirm_ubo

  # v2 : la Gouvernance est en React (`/app/administratif/gouvernance`, API
  # `/api/v1/my/administratif/gouvernance`) ; cette adresse y mène, avec la
  # structure demandée (ou celle du hub par défaut).
  def show
    redirect_to gouvernance_v2_path(structure_id: @structure&.id)
  end

  # Le registre UBO a été confirmé (ou mis à jour) sur le site du SPF Finances :
  # on en garde la date, et le rappel repart pour un an.
  def confirm_ubo
    date = params[:confirmed_on].presence&.to_date || Date.current
    @structure.update!(ubo_confirmed_on: date)
    redirect_to gouvernance_v2_path(structure_id: @structure.id), notice: t("administratio.governance.ubo_confirmed")
  rescue Date::Error
    redirect_to gouvernance_v2_path(structure_id: @structure.id), alert: t("administratio.governance.ubo_bad_date")
  end

  def registre
    pdf = MembersRegisterPdf.new(@structure)
    send_data pdf.render, filename: pdf.filename, type: "application/pdf", disposition: "inline"
  end

  private

  def set_structure
    set_structure_filter(required: true)
    @structure = @filter_structure
  end

  def hub_admin? = current_membership&.admin?
  helper_method :hub_admin?

  def require_hub_admin!
    redirect_to gouvernance_v2_path(structure_id: @structure.id), alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
