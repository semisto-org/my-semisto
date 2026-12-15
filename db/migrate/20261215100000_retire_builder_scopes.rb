# Le Terranova Builder est retiré (2026-12-15). Le scope et l'accès « builder »
# n'existent plus dans le code : on les retire des jetons et des accès déjà
# posés, sans quoi la prochaine modification d'un de ces jetons échouerait sur
# un scope inconnu. Les données du Builder elles-mêmes partent avec
# `bin/rails builder:remove_product_hub`.
class RetireBuilderScopes < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE api_tokens SET scopes = array_remove(scopes, 'builder') WHERE 'builder' = ANY(scopes)"
    execute "DELETE FROM interface_grants WHERE interface = 'builder'"
  end

  def down
    # Rien à rétablir : le Builder n'existe plus.
  end
end
