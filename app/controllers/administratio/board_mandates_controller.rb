# Administratio — les MANDATS au conseil d'administration (gouvernance,
# priorité 4) : nommer, corriger, clore (démission, fin), supprimer une erreur
# de saisie. Admins du hub ; tout revient à l'écran Gouvernance.
class Administratio::BoardMandatesController < Administratio::BaseController
  before_action :require_hub_admin!
  before_action :set_mandate, only: %i[edit update destroy]

  def new
    structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
    @mandate = current_hub.board_mandates.new(structure: structure, starts_on: Date.current, role: "administrateur")
    load_choices
  end

  def create
    @mandate = current_hub.board_mandates.new(mandate_params)
    if @mandate.save
      redirect_to back_to_governance, notice: t("administratio.governance.mandate_created", name: @mandate.full_name)
    else
      load_choices
      render :new, status: :unprocessable_content
    end
  end

  def edit = load_choices

  def update
    if @mandate.update(mandate_params)
      redirect_to back_to_governance, notice: t("administratio.governance.mandate_updated", name: @mandate.full_name)
    else
      load_choices
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @mandate.destroy!
    redirect_to back_to_governance, notice: t("administratio.governance.mandate_deleted", name: @mandate.full_name)
  end

  private

  def set_mandate = @mandate = current_hub.board_mandates.find(params[:id])

  def back_to_governance = administratio_governance_path(structure_id: @mandate.structure_id)

  def load_choices
    @structures = current_hub.structures.ordered
    @members = Member.joins(:member_enrollments).where(member_enrollments: { hub_id: current_hub.id }).distinct.order(:name)
    @assemblies = current_hub.general_assemblies.where(structure_id: @mandate.structure_id).reverse_chronological
  end

  def mandate_params
    params.require(:board_mandate).permit(:structure_id, :member_id, :full_name, :role, :starts_on, :ends_on,
                                          :appointed_by_assembly_id, :published_on, :ended_on, :notes)
  end

  def hub_admin? = current_membership&.admin?

  def require_hub_admin!
    redirect_to administratio_governance_path(structure_id: params[:structure_id]), alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
