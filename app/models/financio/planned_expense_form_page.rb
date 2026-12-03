# v2 (F2) : « Signaler une dépense prévue » (`/app/finances/planned-expenses/new`),
# jumeau du formulaire v1 `financio/planned_expenses/new` (ISC-1546) : les
# libellés, et les choix que l'écran propose (pôles actifs, structures du hub,
# catégories de dépense actives). L'envoi passe par l'API existante
# `POST /financio/planned_expenses`, la même construction que la v1
# (`Expense.build_planned`).
module Financio
  class PlannedExpenseFormPage < Screen
    F = "financio.planned_expenses.new".freeze
    LABELS = %i[title subtitle name name_placeholder amount amount_hint date pole no_pole structure category no_category explain submit cancel].freeze

    def as_json(*)
      { frame: frame_json(:treasury), labels: LABELS.index_with { t("#{F}.#{_1}") },
        created: t("financio.planned_expenses.create.created"),
        default_structure_id: (structure || Structure.default_for(hub))&.id&.to_s,
        min_date: scope.today.iso8601,
        poles: hub.poles.where(enabled: true).order(:position).map { { id: _1.id.to_s, label: _1.label } },
        structures: structures.map { { id: _1.id.to_s, name: _1.name } },
        categories: hub.finance_categories.where(enabled: true, kind: %w[expense both]).order(:position).pluck(:label) }
    end
  end
end
