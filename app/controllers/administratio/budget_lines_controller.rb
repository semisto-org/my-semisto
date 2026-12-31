# Administratio — les LIGNES du budget annuel (priorité 6) : ajouter, corriger un
# montant, une catégorie ou un pôle, retirer. Une ligne d'un budget approuvé ne
# bouge plus (`BudgetLine`) : l'écran le dit au lieu d'échouer en silence.
class Administratio::BudgetLinesController < Administratio::BaseController
  def create
    @budget = current_hub.budgets.find(params[:budget_id])
    line = @budget.lines.build(line_params)
    line.position = @budget.lines.maximum(:position).to_i + 1
    line.save!
    back notice: t("administratio.budgets.line_added")
  rescue ActiveRecord::RecordInvalid
    back alert: line.errors.full_messages.to_sentence
  end

  def update
    line = find_line
    line.update!(line_params)
    back notice: t("administratio.budgets.line_saved")
  rescue ActiveRecord::RecordInvalid
    back alert: line.errors.full_messages.to_sentence
  end

  def destroy
    line = find_line
    if line.destroy
      back notice: t("administratio.budgets.line_removed")
    else
      back alert: line.errors.full_messages.to_sentence
    end
  end

  private

  def find_line
    line = BudgetLine.joins(:budget).where(budgets: { hub_id: current_hub.id }).find(params[:id])
    @budget = line.budget
    line
  end

  # Le montant se saisit en euros (« 1 200,50 » accepté).
  def line_params
    attrs = params.require(:budget_line).permit(:kind, :pole_id, :category, :amount, :notes).to_h
    attrs["pole_id"] = attrs["pole_id"].presence if attrs.key?("pole_id")
    if attrs.key?("amount")
      amount = clamped_amount(attrs.delete("amount"))
      attrs["amount_cents"] = amount || 0
    end
    attrs
  end

  def back(**flash)
    redirect_to administratio_budget_path(structure_id: @budget.structure_id, year: @budget.year, anchor: "lignes"), **flash
  end
end
