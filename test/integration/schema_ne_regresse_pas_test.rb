require "test_helper"

# #1250 — LA PORTE LOCALE : un `db/schema.rb` qui PERD un objet de la branche de
# base, sans migration qui le porte, ne passe pas.
#
# Le pendant de `SchemaSansFantomeTest` (#775, objets qui apparaissent sans
# migration). La logique vit dans `lib/garde_schema.rb` et s'y teste sur des
# fixtures ; ici on la branche sur le VRAI dépôt, c'est-à-dire sur le diff qu'on
# est en train d'écrire.
class SchemaNeRegressePasTest < ActiveSupport::TestCase
  test "aucun objet de db/schema.rb ne disparaît sans migration qui le porte" do
    base = GardeSchema.point_de_base(Rails.root.to_s)
    # Pas de `origin/main` lisible (checkout superficiel, dépôt exporté) : la
    # garde se tait plutôt que d'inventer un verdict. `TN_SCHEMA_REF_BASE`
    # force la référence si l'on veut la comparer à autre chose.
    skip "aucune branche de base lisible (origin/main, main)" if base.nil?

    verdict = GardeSchema.verdict(racine: Rails.root.to_s)
    assert_nil verdict, verdict.to_s
  end
end
