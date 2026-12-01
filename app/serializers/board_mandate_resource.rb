# Gouvernance (priorité 4) — un mandat au conseil d'administration, à l'API.
class BoardMandateResource
  include Alba::Resource
  root_key :board_mandate, :board_mandates
  attributes :id, :structure_id, :member_id, :full_name, :role, :starts_on, :ends_on,
             :appointed_by_assembly_id, :published_on, :ended_on, :notes
  attribute(:current) { |mandate| mandate.current? }
  attribute(:alerts) { |mandate| mandate.alerts.map(&:to_s) }
end
