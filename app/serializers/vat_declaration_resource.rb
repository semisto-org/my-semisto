# TVA (priorité 5) — un dépôt de déclaration inscrit, à l'API.
class VatDeclarationResource
  include Alba::Resource
  root_key :vat_declaration, :vat_declarations
  attributes :id, :structure_id, :year, :quarter, :filed_on, :paid_on, :grids, :balance_cents,
             :restitution_requested, :notes
  attribute(:period) { |declaration| declaration.period.key }
  attribute(:due_on) { |declaration| declaration.due_on }
  attribute(:late) { |declaration| declaration.late? }
end
