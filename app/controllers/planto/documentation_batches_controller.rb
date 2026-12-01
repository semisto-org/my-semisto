# ISC-1497/1498 — Nova en lot depuis l'accueil de Planto : « documente les
# fiches muettes sur ce critère », « documente ce genre ». Le lot part en file
# (une fiche à la fois, Planto::DocumentJob) et l'on atterrit dans l'espace
# « À valider », où sa progression et ses propositions arrivent en direct.
class Planto::DocumentationBatchesController < Planto::BaseController
  before_action :require_planto_grant!

  def create
    scope, label = perimeter
    return redirect_to(planto_root_path, alert: t("planto.documentation.batch.invalid")) unless scope

    batch = Plant::DocumentationBatch.launch!(scope, kind: params[:scope_kind], label: label, requested_by: Current.user)
    if batch
      redirect_to planto_suggestions_path, notice: t("planto.documentation.batch.launched", count: batch.total, label: label)
    else
      redirect_to planto_root_path, notice: t("planto.documentation.batch.nothing")
    end
  end

  private

  # Le périmètre vit au modèle (`Plant::DocumentationBatch.perimeter`) : l'API
  # lance les mêmes lots, aux mêmes bornes. Cet écran-ci n'offre que le critère
  # et le genre — la sélection part du tableur (`Planto::SuggestionsController#batch`).
  def perimeter
    return unless %w[criterion genus].include?(params[:scope_kind].to_s)

    Plant::DocumentationBatch.perimeter(params[:scope_kind], field: params[:field], genus_id: params[:genus_id])
  end
end
