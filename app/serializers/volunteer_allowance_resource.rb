# Priorité 8 — un défraiement forfaitaire de volontaire, à l'API.
class VolunteerAllowanceResource
  include Alba::Resource
  root_key :volunteer_allowance, :volunteer_allowances
  attributes :id, :structure_id, :user_id, :volunteer_name, :volunteer_email, :on, :days, :amount_cents,
             :special_category, :purpose, :expense_id, :created_at
  attribute(:volunteer) { |a| a.volunteer_label }
end
