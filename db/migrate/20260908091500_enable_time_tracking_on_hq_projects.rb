# #1138 — LES QG EXISTANTS DEVIENNENT POINTABLES, comme ceux qui naîtront.
#
# `Hub#ensure_hq!` fait désormais naître le QG avec le suivi du temps activé. Les QG
# déjà nés, eux, portent le défaut `false` de la colonne : le tiroir de pointage ne les
# propose pas, et seul un admin pouvait le corriger, projet par projet, depuis le menu
# de réglages. Le QG est pourtant le projet où l'on enregistre les heures qui ne
# concernent aucun projet en particulier — l'import legacy activait bien le drapeau sur
# l'ancien QG. La passe aligne l'existant sur la nouvelle naissance.
#
# Elle ne touche QUE les QG (`kind = 'hq'`) qui ne l'ont pas : un QG déjà activé n'est
# pas réécrit, et aucun autre `kind` n'est concerné — le défaut `false` reste le bon
# pour un projet ordinaire. En SQL, sans modèle : une migration qui dépend des classes
# de l'app casse à la première renommée.
#
# Pas de `down` : on ne saurait pas distinguer les QG que cette passe a activés de ceux
# qu'un admin avait activés à la main, et les recoucher tous effacerait leur décision.
class EnableTimeTrackingOnHqProjects < ActiveRecord::Migration[8.1]
  def up
    # `self.class.` — `backfill!` est une méthode DE CLASSE (c'est ce qui la rend
    # appelable seule depuis un test ou une console) ; l'appeler nue depuis `up`,
    # méthode d'instance, lèverait `NoMethodError` au `db:prepare` du conteneur.
    self.class.backfill!
  end

  def down
    # Volontairement vide : voir l'en-tête. Rien à défaire sans perdre une décision.
  end

  # Le RATTRAPAGE, appelable seul : c'est ce qui se teste. Idempotent par sa clause
  # WHERE — le rejouer ne change plus rien une fois les QG alignés.
  def self.backfill!(connection = ActiveRecord::Base.connection)
    connection.execute(<<~SQL.squish)
      UPDATE projects
         SET time_tracking_enabled = TRUE
       WHERE kind = 'hq'
         AND time_tracking_enabled = FALSE
    SQL
  end
end
