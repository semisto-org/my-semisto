# Gouvernance (priorité 4) — un mandat au conseil d'administration, à l'API.
class BoardMandateResource
  include Alba::Resource
  root_key :board_mandate, :board_mandates
  attributes :id, :structure_id, :full_name, :role, :starts_on, :ends_on,
             :appointed_by_assembly_id, :published_on, :ended_on
  # Le membre lié et les notes ne vont qu'aux admins du hub, comme le
  # formulaire de mandat qui les montre (l'écran v1 ne les affiche pas).
  attribute(:member_id) { |mandate| mandate.member_id if params[:admin] }
  attribute(:notes) { |mandate| mandate.notes if params[:admin] }
  attribute(:current) { |mandate| mandate.current? }
  attribute(:alerts) { |mandate| mandate.alerts.map(&:to_s) }
end
