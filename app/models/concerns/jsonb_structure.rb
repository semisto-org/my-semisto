# Garantit qu'une colonne jsonb porte sa STRUCTURE, jamais le texte qui la décrit.
#
# L'extraction legacy livre le jsonb en texte brut (`"[\"fruit\"]"`), et l'assigner
# tel quel range toute la liste dans une chaîne. Le défaut est silencieux : la
# lecture Ruby renvoie une chaîne d'allure correcte, mais côté PostgreSQL
# `jsonb_typeof` vaut `string` et TOUT opérateur de tableau cesse de matcher — une
# recherche à facettes répond « 0 résultat » sur des données pourtant présentes.
#
# Le même piège avait déjà coûté l'annuaire (`members.expertise`, bug Michael
# 2026-07-10). L'invariant se pose donc au modèle : toute source — formulaire,
# import, API, console — passe par ici.
module JsonbStructure
  extend ActiveSupport::Concern

  class_methods do
    # `jsonb_structure :edible_parts, :harvest_months, default: []`
    def jsonb_structure(*columns, default: [])
      columns.each do |column|
        define_method(:"#{column}=") do |value|
          super(JsonbStructure.parse(value, default))
        end
      end
    end
  end

  # Rend la structure portée par `value`. Une chaîne qui contient du JSON est
  # relue ; une chaîne qui n'en est pas est laissée telle quelle (elle a un sens
  # pour quelqu'un), et le vide retombe sur le défaut de la colonne.
  def self.parse(value, default = [])
    case value
    when nil then default
    when Array, Hash then value
    when String
      stripped = value.strip
      return default if stripped.empty?
      return stripped unless stripped.start_with?("[", "{")

      parsed = JSON.parse(stripped) rescue nil
      parsed.nil? ? stripped : parsed
    else value
    end
  end
end
