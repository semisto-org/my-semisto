# TVA (priorité 5) — la déclaration d'un trimestre telle que l'écran la calcule :
# toutes les grilles (en cents, zéros compris), le solde, les contrôles ouverts,
# l'échéance et le dépôt inscrit s'il y en a un (avec ce qui a bougé depuis).
class VatReturnResource
  include Alba::Resource
  attribute(:quarter) { |vat| vat.quarter.key }
  attribute(:structure_id) { |vat| vat.structure&.id }
  attribute(:franchise) { |vat| vat.franchise? || false }
  attribute(:grids) { |vat| (VatReturn::GRIDS + %w[71 72]).index_with { |g| vat.public_send(:"grid_#{g}") } }
  attribute(:balance_cents, &:balance)
  attribute(:out_of_scope_cents, &:out_of_scope_total)
  attribute(:due_on) { |vat| vat.quarter.due_on }
  attribute(:ready, &:ready?)
  attribute(:checks) do |vat|
    vat.completeness_checks.map { |c| { key: c[:key].to_s, count: c[:items].size, ids: c[:items].map(&:id) } }
  end
  attribute(:adjustments) { |vat| VatAdjustmentResource.new(vat.adjustments).serializable_hash }
  attribute(:declaration) do |vat|
    next nil unless vat.declaration
    VatDeclarationResource.new(vat.declaration).serializable_hash.merge("drift" => vat.declaration.drift(vat))
  end
end
