# ISC-221 — la palette pointe le catalogue botanique INTERNE (Planto) au lieu du
# stub `external_variety_id`, qui n'a jamais eu de consommateur externe réel
# (cf. Changelog ISA 2026-07-02 : « la frontière utile n'est pas app vs satellite »).
#
# La FK est nullable et la saisie libre reste : un designer note souvent une espèce
# avant qu'elle n'existe au catalogue, et lui refuser la saisie bloquerait son
# travail. `external_variety_id` est conservée le temps de la reprise legacy —
# suppression à planifier une fois l'import réel passé.
class AddVarietyToPaletteItems < ActiveRecord::Migration[8.1]
  def change
    add_reference :palette_items, :variety, null: true, foreign_key: { to_table: :plant_varieties }
  end
end
