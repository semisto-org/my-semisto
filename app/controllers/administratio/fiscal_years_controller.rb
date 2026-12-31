# Administratio — les EXERCICES d'une structure (audit comptable 2026-10-20,
# priorité 2) : la liste, le bilan d'un exercice avec ses contrôles avant
# clôture, puis la clôture et la réouverture (admins du hub). Tout le calcul
# vit dans `FiscalYearReport`, tout le geste dans `FiscalYear`.
class Administratio::FiscalYearsController < Administratio::BaseController
  before_action :set_fiscal_year, only: %i[show close reopen accounts annex update_annex update_approval]
  before_action :require_hub_admin!, only: %i[close reopen update_annex update_approval]

  def index
    set_structure_filter(required: true)
    @structure = @filter_structure
    # La liste est l'écran React (`/app/administration/fiscal-years`, qui crée à la demande les exercices
    # manquants comme ici) : la structure est celle du hub que la garde vient de retenir.
    redirects_to_react(structure_id: @structure&.id)
  end

  def show
    # Le sélecteur de structure de la barre ramène à la liste de l'autre structure.
    if params[:structure_id].present? && params[:structure_id].to_s != @fiscal_year.structure_id.to_s
      return redirect_to administratio_fiscal_years_path(structure_id: params[:structure_id])
    end
    @filter_structures = current_hub.structures.ordered
    # 2026-10-22 — changer d'exercice dans la barre, depuis la page d'un
    # exercice, ouvre celui de la même structure.
    if (year = params[:exercice].to_i).positive? && year != @fiscal_year.starts_on.year
      other = @fiscal_year.structure.fiscal_years.where("EXTRACT(YEAR FROM starts_on) = ?", year).first
      return redirect_to(other ? administratio_fiscal_year_path(other) : administratio_fiscal_years_path(structure_id: @fiscal_year.structure_id))
    end
    align_fiscal_year_on(@fiscal_year.starts_on.year)
    @fiscal_year_read = true
    @filter_structure = @structure = @fiscal_year.structure
    # La fiche de l'exercice est un tiroir de l'écran React (bilan, contrôles, comptes annuels, approbation,
    # clôture) ; l'exercice est celui que la garde a retrouvé dans le hub, sa structure aussi.
    redirects_to_react(id: @fiscal_year.id, structure_id: @fiscal_year.structure_id)
  end

  # Priorité 3 — les comptes annuels en PDF : pour l'assemblée générale, puis
  # le dépôt au greffe. « Projet » sur chaque page tant que l'exercice est ouvert.
  def accounts
    pdf = FiscalYearAccountsPdf.new(@fiscal_year)
    send_data pdf.render, filename: pdf.filename, type: "application/pdf", disposition: "inline"
  end

  # L'annexe : ce que les pièces ne savent pas (biens durables, stocks, dettes
  # hors pièces, règles d'évaluation, droits et engagements).
  def annex
    redirects_to_react(id: @fiscal_year.id, structure_id: @fiscal_year.structure_id)
  end

  # Priorité 4 — l'AG qui a approuvé les comptes, la décharge, le dépôt au greffe.
  def update_approval
    attrs = params.require(:approval).permit(:approved_by_assembly_id, :discharge_granted, :filed_on).to_h
    attrs["approved_by_assembly_id"] = attrs["approved_by_assembly_id"].presence
    attrs["filed_on"] = attrs["filed_on"].presence
    @fiscal_year.record_approval!(attrs)
    redirect_to administratio_fiscal_year_path(@fiscal_year, anchor: "approbation"), notice: t("administratio.fiscal_years.approval_saved")
  rescue ActiveRecord::RecordInvalid
    redirect_to administratio_fiscal_year_path(@fiscal_year, anchor: "approbation"), alert: @fiscal_year.errors.full_messages.to_sentence
  end

  def update_annex
    @fiscal_year.update_annex!(annex_params)
    redirect_to administratio_fiscal_year_path(@fiscal_year, anchor: "comptes-annuels"), notice: t("administratio.fiscal_years.annex_saved")
  rescue ActiveRecord::RecordInvalid
    redirect_to annexe_administratio_fiscal_year_path(@fiscal_year), alert: @fiscal_year.errors.full_messages.to_sentence
  end

  def close
    @fiscal_year.close!(by: Current.user)
    redirect_to administratio_fiscal_year_path(@fiscal_year), notice: t("flash.administratio_fiscal_years.closed", label: @fiscal_year.label)
  rescue ActiveRecord::RecordInvalid
    redirect_to administratio_fiscal_year_path(@fiscal_year), alert: @fiscal_year.errors.full_messages.to_sentence
  end

  def reopen
    @fiscal_year.reopen!(by: Current.user, reason: params[:reason])
    redirect_to administratio_fiscal_year_path(@fiscal_year), notice: t("flash.administratio_fiscal_years.reopened", label: @fiscal_year.label)
  rescue ActiveRecord::RecordInvalid
    redirect_to administratio_fiscal_year_path(@fiscal_year), alert: @fiscal_year.errors.full_messages.to_sentence
  end

  private

  def set_fiscal_year = @fiscal_year = current_hub.fiscal_years.find(params[:id])

  def annex_params
    params.require(:annex).permit(*FiscalYear::ANNEX_TEXTS, patrimoine: FiscalYear::MANUAL_ASSETS).to_h
  end

  def hub_admin? = current_membership&.admin?
  helper_method :hub_admin?

  def require_hub_admin!
    redirect_to administratio_fiscal_year_path(@fiscal_year), alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
