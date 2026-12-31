# « D'où vient ce chiffre ? » (CA du 2026-10-26) : le détail de chaque montant
# calculé de la lentille Finances, survolé puis cliqué (`financio/_calculation`).
#
# Les détails eux-mêmes vivent dans `Financio::Calculations`, hors de la vue, pour
# que l'API de l'écran v2 serve les mêmes. Ce module les rend : chaque
# `calcul_*` d'une vue y est délégué, avec la structure choisie de l'écran.
module FinancioCalculationsHelper
  # Le montant `value` (le bloc) devient survolable et cliquable.
  def financio_calculation(calculation, align: :right, testid: nil, &block)
    render "financio/calculation", calculation: calculation, value: capture(&block), align: align, testid: testid
  end

  # Hors de la lentille (le reporting du Design Labs Dashboard), pas de structure.
  def financio_calculations
    @financio_calculations ||= Financio::Calculations.new(structure_param: (structure_param if respond_to?(:structure_param)))
  end

  delegate :available_calculation, :autonomy_calculation, :result_calculation, :outstanding_calculation, :projection_calculation, :ledger_total_calculation, :ledger_result_calculation, :category_calculation, :person_calculation, :pole_revenues_calculation, :pole_expenses_calculation, :pole_contribution_calculation, :pole_per_hour_calculation, :market_calculation, :poles_result_calculation, :dl_collected_calculation, :dl_hours_calculation, :dl_balance_calculation, :dl_per_hour_calculation, :training_calculation, :m2_calculation, :financio_m2_amount, :km_cost_calculation,
           to: :financio_calculations
end
