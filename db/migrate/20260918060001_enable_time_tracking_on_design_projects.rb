# #1284 — LES CHANTIERS EXISTANTS DEVIENNENT POINTABLES, comme ceux qui naîtront.
#
# `Project` fait désormais naître un chantier (`kind = 'design'`) avec le suivi du
# temps activé. Les chantiers déjà nés DANS Terranova, eux, portent le défaut `false`
# de la colonne : le tiroir de pointage ne les propose pas, et seul un admin du hub
# pouvait le corriger, projet par projet, depuis le menu de réglages. C'est ce qu'a
# rencontré Eric Renaux le 2026-09-05 — les huit chantiers dont il est membre étaient
# tous éteints, si bien que son sélecteur ne proposait aucun chantier du tout.
#
# Le chantier est l'unité facturable de Semisto : l'import legacy activait bien le
# drapeau sur chacun des chantiers qu'il créait (`Legacy::Conceptio::ProjectImporter`).
# La passe aligne l'existant sur la nouvelle naissance — exactement ce que #1138 a fait
# pour les QG.
#
# Elle ne touche QUE les chantiers qui ne l'ont pas, et jamais un GABARIT (`is_template`)
# : on ne pointe pas des heures sur un modèle de chantier. Un chantier déjà activé n'est
# pas réécrit, et aucun autre `kind` n'est concerné — le défaut `false` reste le bon pour
# un projet ordinaire. En SQL, sans modèle : une migration qui dépend des classes de
# l'app casse à la première renommée.
#
# RENUMÉROTÉE le 2026-09-20 (060000 → 060001) : même numéro que `add_task_to_nova_usage_events`
# (#1186), voir l'en-tête de celle-ci. Rejouer ce rattrapage est sans effet une fois les
# chantiers alignés — c'est sa clause WHERE qui le garantit.
#
# Pas de `down` : on ne saurait pas distinguer les chantiers que cette passe a activés de
# ceux qu'un admin avait activés à la main, et les recoucher tous effacerait leur décision.
class EnableTimeTrackingOnDesignProjects < ActiveRecord::Migration[8.1]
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
  # WHERE — le rejouer ne change plus rien une fois les chantiers alignés.
  def self.backfill!(connection = ActiveRecord::Base.connection)
    connection.execute(<<~SQL.squish)
      UPDATE projects
         SET time_tracking_enabled = TRUE
       WHERE kind = 'design'
         AND is_template = FALSE
         AND time_tracking_enabled = FALSE
    SQL
  end
end
