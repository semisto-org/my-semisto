# Les colonnes jsonb du catalogue botanique contiennent du TEXTE JSON au lieu de la
# structure : `"[\"fruit\"]"` (chaîne) plutôt que `["fruit"]` (tableau). L'extraction
# legacy livrait le jsonb en texte brut et l'assignation l'a rangé tel quel — le
# même défaut que `members.expertise` en son temps.
#
# Conséquence, invisible jusqu'à ce qu'on cherche : `jsonb_typeof` vaut `string`,
# donc tout opérateur de tableau (`?|`, `jsonb_array_elements_text`) ne matche
# RIEN. Les 1113 fiches de production répondaient « 0 espèce » à « comestible :
# fruit » alors que 207 d'entre elles portent un fruit comestible.
#
# On reconvertit chaque valeur textuelle en la structure qu'elle décrit. Idempotent
# (seules les valeurs de type `string` sont touchées) et sans perte : la chaîne
# devient exactement le tableau ou l'objet qu'elle représentait. Les rares valeurs
# qui ne sont pas du JSON valide sont laissées en place plutôt que perdues.
class NormalizePlantJsonbColumns < ActiveRecord::Migration[8.1]
  SPECIES_COLUMNS = %w[
    eco_services_needed eco_services_provided edible_parts exposures flower_colors
    flowering_months fruiting_months harvest_months native_countries planting_seasons
    propagation_methods pruning_months resource_parts soil_ph soil_texture soil_types
    specific_pollinators toxicity transformations
  ].freeze

  VARIETY_COLUMNS = %w[characteristics labels].freeze

  def up
    normalize("plant_species", SPECIES_COLUMNS)
    normalize("plant_varieties", VARIETY_COLUMNS)
  end

  # Irréversible par choix : re-sérialiser en texte restaurerait le défaut.
  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def normalize(table, columns)
    columns.each do |column|
      next unless column_exists?(table.to_sym, column.to_sym)

      # `#>> '{}'` extrait le texte porté par la valeur jsonb ; le cast le relit
      # comme structure. Le garde-fou `jsonb_typeof = 'string'` rend l'opération
      # rejouable, et le filtre sur les délimiteurs évite de caster une chaîne qui
      # n'est pas du JSON (« bien drainé » resterait alors telle quelle).
      updated = execute(<<~SQL.squish).cmd_tuples
        UPDATE #{table}
        SET #{column} = (#{column} #>> '{}')::jsonb
        WHERE jsonb_typeof(#{column}) = 'string'
          AND (#{column} #>> '{}') ~ '^\\s*[\\[{]'
      SQL
      say "#{table}.#{column} : #{updated} valeurs converties", true
    end
  end
end
