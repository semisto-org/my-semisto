# Administratio — les MANDATS au conseil d'administration (gouvernance,
# priorité 4) : nommer, corriger, clore (démission, fin), supprimer une erreur
# de saisie. Admins du hub ; tout revient à l'écran Gouvernance.
#
# v2 : le formulaire est le tiroir de l'écran React Gouvernance
# (`/app/administratif/gouvernance?piece=nouveau|:id`, API
# `/api/v1/administratio/mandates`) : `new` et `edit` y mènent. Les écritures
# restent là pour les formulaires déjà ouverts ; un refus se lit sur l'écran React.
class Administratio::BoardMandatesController < Administratio::BaseController
  before_action :require_hub_admin!
  before_action :set_mandate, only: %i[edit update destroy]

  def new
    structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
    redirect_to gouvernance_v2_path(structure_id: structure&.id, piece: "nouveau")
  end

  def create
    @mandate = current_hub.board_mandates.new(mandate_params)
    if @mandate.save
      redirect_to back_to_governance, notice: t("administratio.governance.mandate_created", name: @mandate.full_name)
    else
      redirect_to gouvernance_v2_path(structure_id: @mandate.structure_id, piece: "nouveau"), alert: @mandate.errors.full_messages.to_sentence
    end
  end

  def edit
    redirect_to gouvernance_v2_path(structure_id: @mandate.structure_id, piece: @mandate.id)
  end

  def update
    if @mandate.update(mandate_params)
      redirect_to back_to_governance, notice: t("administratio.governance.mandate_updated", name: @mandate.full_name)
    else
      redirect_to gouvernance_v2_path(structure_id: @mandate.structure_id, piece: @mandate.id), alert: @mandate.errors.full_messages.to_sentence
    end
  end

  def destroy
    @mandate.destroy!
    redirect_to back_to_governance, notice: t("administratio.governance.mandate_deleted", name: @mandate.full_name)
  end

  private

  def set_mandate = @mandate = current_hub.board_mandates.find(params[:id])

  def back_to_governance = gouvernance_v2_path(structure_id: @mandate.structure_id)

  def mandate_params
    params.require(:board_mandate).permit(:structure_id, :member_id, :full_name, :role, :starts_on, :ends_on,
                                          :appointed_by_assembly_id, :published_on, :ended_on, :notes)
  end

  def hub_admin? = current_membership&.admin?

  def require_hub_admin!
    redirect_to gouvernance_v2_path(structure_id: params[:structure_id].presence), alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
