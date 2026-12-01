# ISC-237 — le provisioning de hub (interface réseau superadmin) capture la devise
# du hub dès la création (formulaire : nom, slug, locale, pays, devise). Défaut EUR
# (réseau européen), non nul comme default_locale/timezone.
class AddCurrencyToHubs < ActiveRecord::Migration[8.1]
  def change
    add_column :hubs, :currency, :string, default: "EUR", null: false
  end
end
