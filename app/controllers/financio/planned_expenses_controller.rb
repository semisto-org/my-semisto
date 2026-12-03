# ISC-1546 — « Signaler une dépense prévue » : la SEULE écriture de la lentille
# Finances. Tout membre qui a le droit `financio` peut annoncer une dépense
# qu'il s'apprête à engager ; elle entre aussitôt dans la projection de
# trésorerie, et les personnes qui tiennent les comptes la retrouvent dans
# Administratif au statut « prévue ».
#
# Le montant se saisit TVA COMPRISE, parce que c'est ainsi qu'on pense une
# dépense à venir (« ça coûtera 1 200 € ») : il est rangé à taux 0, et c'est
# Administratif qui posera la vraie ventilation HT/TVA quand la facture
# arrivera. Une dépense prévue ne compte jamais dans le résultat — seulement
# dans la trésorerie projetée.
#
# L'auteur peut la RETIRER tant qu'elle est encore « prévue » ; passée en
# traitement, elle appartient aux comptes.
#
# Le formulaire est en v2 (/app/finances/planned-expenses/new, qui passe par
# l'API) ; ces deux gestes restent pour un formulaire HTML.
class Financio::PlannedExpensesController < Financio::BaseController
  def create
    # La construction vit au modèle (`Expense.build_planned`, partagée avec l'API).
    @expense = Expense.build_planned(
      hub: current_hub, requested_by: Current.user, attributes: planned_params,
      structure_id: params.dig(:expense, :structure_id), pole_id: params.dig(:expense, :pole_id)
    )
    if @expense.save
      redirect_to financio_treasury_path(structure_id: @expense.structure_id), notice: t(".created")
    else
      redirect_to "/app/finances/planned-expenses/new?#{{ structure_id: structure_param }.to_query}",
                  alert: @expense.errors.full_messages.to_sentence
    end
  end

  def destroy
    expense = current_hub.expenses.planned_by(Current.user).find_by(id: params[:id])
    if expense
      expense.destroy!
      redirect_to financio_treasury_path(structure_id: structure_param), notice: t(".destroyed")
    else
      redirect_to financio_treasury_path(structure_id: structure_param), alert: t(".not_yours")
    end
  end

  private

  def planned_params
    params.require(:expense).permit(:name, :amount_excl_vat_euros, :payment_date, :category)
  end
end
