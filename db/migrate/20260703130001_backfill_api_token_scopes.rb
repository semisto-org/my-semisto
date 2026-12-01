# ISC-225 — les tokens existants sont Projecto hub-scopés par construction (créés
# avant la colonne `scopes`). On leur pose le scope `projecto` pour que le nouvel
# enforcement de scope ne les verrouille pas (aucune régression sur l'auth API).
class BackfillApiTokenScopes < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE api_tokens SET scopes = ARRAY['projecto'] WHERE cardinality(scopes) = 0"
  end

  def down
    # No-op : on ne retire pas les scopes au rollback.
  end
end
