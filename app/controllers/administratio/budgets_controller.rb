# Administratio — le BUDGET ANNUEL d'une structure (audit comptable 2026-10-20,
# priorité 6) : le créer (vide ou pré-rempli du réalisé de l'année d'avant), en
# ajuster les lignes, le faire approuver par l'AG, et le suivre contre le
# réalisé. Le calcul vit dans `BudgetComparison`, les gestes dans `Budget`.
# Approuver ou retirer l'approbation engage l'association : admins du hub.
class Administratio::BudgetsController < Administratio::BaseController
  before_action :set_budget
  before_action :require_hub_admin!, only: %i[approve withdraw_approval]

  def show
    @comparison = @budget.comparison if @budget.persisted?
    @years = Budget.years_for(@structure)
    @poles = current_hub.poles.order(:position, :label)
    @assemblies = current_hub.general_assemblies.where(structure: @structure).reverse_chronological
  end

  # Créer le budget de l'année : vide, ou pré-rempli du réalisé de l'année
  # d'avant. Sur un budget existant (brouillon), `prefill` remplace ses lignes.
  def create
    if params[:prefill] == "1"
      @budget.prefill!
      notice = t("administratio.budgets.prefilled", year: @budget.year - 1)
    else
      @budget.save!
      notice = t("administratio.budgets.created")
    end
    redirect_to budget_path, notice: notice
  rescue ActiveRecord::RecordInvalid
    redirect_to budget_path, alert: @budget.errors.full_messages.to_sentence
  end

  def update
    @budget.update!(params.require(:budget).permit(:notes))
    redirect_to budget_path, notice: t("administratio.budgets.saved")
  rescue ActiveRecord::RecordInvalid
    redirect_to budget_path, alert: @budget.errors.full_messages.to_sentence
  end

  def approve
    assembly = current_hub.general_assemblies.find_by(id: params[:approved_by_assembly_id])
    @budget.approve!(assembly)
    redirect_to budget_path, notice: t("administratio.budgets.approved")
  rescue ActiveRecord::RecordInvalid
    redirect_to budget_path, alert: @budget.errors.full_messages.to_sentence
  end

  def withdraw_approval
    @budget.withdraw_approval!
    redirect_to budget_path, notice: t("administratio.budgets.approval_withdrawn")
  end

  private

  def set_budget
    set_structure_filter(required: true)
    @structure = @filter_structure
    year = params[:year].to_i
    year = (exercice_annee || Date.current.year) unless year.between?(2001, 2199)
    aligner_exercice_sur(year) if year <= Date.current.year
    @exercice_lu = true
    @budget = Budget.for(@structure, year)
  end

  def budget_path(**extra)
    administratio_budget_path(structure_id: @structure.id, year: @budget.year, **extra)
  end

  def hub_admin? = current_membership&.admin?
  helper_method :hub_admin?

  def require_hub_admin!
    redirect_to budget_path, alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
