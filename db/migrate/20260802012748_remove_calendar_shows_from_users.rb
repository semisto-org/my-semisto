# Le second temps du renommage commencé par `AddViewPreferencesToUsers` (#527).
#
# On n'avait pas renommé `calendar_shows` en `view_preferences` : on avait ajouté
# la nouvelle colonne et recopié son contenu, pour qu'un ancien conteneur encore
# vivant pendant un déploiement de `main` ne cherche pas une colonne disparue.
# Ce temps-là est passé — le code déployé nomme `view_preferences` depuis une
# cinquantaine de commits, et plus rien ne nomme `calendar_shows`. La colonne
# peut tomber.
#
# Réversible, mais le `down` ne rend que la colonne, pas son contenu : la vérité
# des préférences d'écran vit dans `view_preferences` depuis la recopie.
class RemoveCalendarShowsFromUsers < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :calendar_shows, :jsonb, default: {}, null: false
  end
end
