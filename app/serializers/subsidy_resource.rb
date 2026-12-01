# Priorité 6 (partie 2) — un subside, à l'API : la décision, ce qui est reçu, à
# recevoir et justifié, l'échéance du rapport, et les pièces reliées.
class SubsidyResource
  include Alba::Resource
  root_key :subsidy, :subsidies
  attributes :id, :structure_id, :funder_id, :funder_name, :title, :reference, :project_id, :pole_id, :status,
             :granted_cents, :decided_on, :period_starts_on, :period_ends_on, :report_due_on, :reported_on, :notes
  attribute(:received_cents, &:received_cents)
  attribute(:announced_cents, &:announced_cents)
  attribute(:to_receive_cents, &:to_receive_cents)
  attribute(:justified_cents, &:justified_cents)
  attribute(:to_justify_cents, &:to_justify_cents)
  attribute(:report_state) { |subsidy| subsidy.report_state&.to_s }
  attribute(:revenue_ids) { |subsidy| subsidy.revenues.map(&:id) }
  attribute(:expense_ids) { |subsidy| subsidy.expenses.map(&:id) }
end
