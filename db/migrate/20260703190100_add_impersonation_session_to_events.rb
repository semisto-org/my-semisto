# ISC-239 — attribution annotée. Pendant une impersonation, l'Event porte
# l'`actor` impersoné (l'action apparaît côté hub comme la sienne) MAIS reste
# rattaché à la session d'impersonation, donc à l'acteur réel (le superadmin).
# Colonne nullable : la quasi-totalité des Events n'a pas d'impersonation.
class AddImpersonationSessionToEvents < ActiveRecord::Migration[8.1]
  def change
    add_reference :events, :impersonation_session, null: true, foreign_key: true, index: true
  end
end
