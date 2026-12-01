require "test_helper"

# #775 — LE SCHÉMA NE DÉCLARE QUE CE QUE LES MIGRATIONS CRÉENT.
#
# Trouvé en travaillant sur les savoirs de Nova : `db/schema.rb` déclarait une
# table `nova_skills` qu'AUCUNE migration ne créait. Elle y était entrée par le
# commit ffb0ba07 — « Activité : défilement au-delà de 100 événements », qui n'a
# rien à voir. C'est la signature d'un `db:migrate` lancé sur une base de dév
# portant les restes d'un essai abandonné : le dump ramasse la table et la fait
# voyager dans une PR sans rapport.
#
# Ce n'est pas cosmétique. `db:prepare` ne LIT le schéma que pour une base
# NEUVE ; sur une base existante il joue les migrations en attente. La table
# n'existait donc pas en production, pendant que le schéma affirmait le
# contraire — et un test qui s'y serait appuyé serait passé au vert ici en
# cassant là-bas.
#
# Le test compare deux listes de noms plutôt que deux bases : il tourne en une
# fraction de seconde et n'a besoin d'aucune connexion.
class SchemaSansFantomeTest < ActiveSupport::TestCase
  test "aucune table du schéma n'est absente des migrations" do
    schema = Rails.root.join("db/schema.rb").read
    tables = schema.scan(/create_table "([a-z0-9_]+)"/).flatten.uniq
    assert_operator tables.size, :>, 100, "le schéma est illisible — le test mesurerait le vide"

    migrations = Dir[Rails.root.join("db/migrate/*.rb")].map { |f| File.read(f) }.join("\n")
    fantomes = tables.reject { |t| migrations.include?(t) }

    assert_empty fantomes, <<~MSG
      #{fantomes.size} table(s) déclarée(s) dans db/schema.rb qu'aucune migration ne crée :
      #{fantomes.map { |t| "  · #{t}" }.join("\n")}

      Une base de dév portant les restes d'un essai abandonné suffit à faire
      voyager une table dans un dump. La production, elle, ne l'aura pas : elle
      joue les migrations, pas le schéma.

      Écris la migration manquante, ou retire la table du schéma en régénérant
      depuis une base propre.
    MSG
  end
end
