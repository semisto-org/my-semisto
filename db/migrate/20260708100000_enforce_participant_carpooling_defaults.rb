# ISC-272 — covoiturage My Semisto : les colonnes existent déjà (participants) mais
# sans défaut ni NOT NULL. On aligne sur la parité legacy : `carpooling` défaut
# « none » NOT NULL, `departure_*` défaut "" NOT NULL — pour que la lecture (listes
# conducteurs/chercheurs) et l'exclusion « none » n'aient jamais à gérer de NULL.
class EnforceParticipantCarpoolingDefaults < ActiveRecord::Migration[8.1]
  def up
    Participant.reset_column_information
    execute "UPDATE participants SET carpooling = 'none' WHERE carpooling IS NULL"
    execute "UPDATE participants SET departure_city = '' WHERE departure_city IS NULL"
    execute "UPDATE participants SET departure_postal_code = '' WHERE departure_postal_code IS NULL"
    execute "UPDATE participants SET departure_country = '' WHERE departure_country IS NULL"

    change_column_default :participants, :carpooling, from: nil, to: "none"
    change_column_default :participants, :departure_city, from: nil, to: ""
    change_column_default :participants, :departure_postal_code, from: nil, to: ""
    change_column_default :participants, :departure_country, from: nil, to: ""

    change_column_null :participants, :carpooling, false, "none"
    change_column_null :participants, :departure_city, false, ""
    change_column_null :participants, :departure_postal_code, false, ""
    change_column_null :participants, :departure_country, false, ""
  end

  def down
    change_column_null :participants, :carpooling, true
    change_column_null :participants, :departure_city, true
    change_column_null :participants, :departure_postal_code, true
    change_column_null :participants, :departure_country, true

    change_column_default :participants, :carpooling, from: "none", to: nil
    change_column_default :participants, :departure_city, from: "", to: nil
    change_column_default :participants, :departure_postal_code, from: "", to: nil
    change_column_default :participants, :departure_country, from: "", to: nil
  end
end
