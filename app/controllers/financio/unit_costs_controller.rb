# ISC-1547 → ISC-1549 — « Coûts et budget » : ce que coûte vraiment une
# formation par participant·e, un m² de design, et le projet de budget de
# l'année suivante, pré-rempli depuis le réalisé et exportable pour l'AG.
require "csv"

class Financio::UnitCostsController < Financio::BaseController
  def show
    @unit_costs = Financio::UnitCosts.new(@scope)
  end

  # Le projet de budget en CSV (séparateur « ; », montants en euros avec une
  # virgule : ce qu'un tableur belge ouvre sans question).
  def budget
    @unit_costs = Financio::UnitCosts.new(@scope)
    csv = CSV.generate(col_sep: ";") do |rows|
      rows << t(".columns").values
      # Pôle et catégorie sont saisis à la main : neutralisés, un tableur ne les
      # prend jamais pour une formule.
      @unit_costs.budget_lines.each do |line|
        rows << [ CelluleCsv.sans_formule(line.pole&.label || t("financio.common.without_pole")),
                  t(".kinds.#{line.kind}"),
                  CelluleCsv.sans_formule(line.category || t("financio.common.unclassified")),
                  format("%.2f", line.cents / 100.0).tr(".", ","),
                  "" ]
      end
    end
    filename = "projet-budget-#{@unit_costs.budget_year}-#{(@structure&.name || "toutes-structures").parameterize}.csv"
    send_data "﻿#{csv}", filename: filename, type: "text/csv; charset=utf-8"
  end
end
