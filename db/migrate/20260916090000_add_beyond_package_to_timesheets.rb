# ISC-1235 (#1242) — LES HEURES HORS FORFAIT CLIENT.
#
# La ligne d'heures ne connaissait que deux natures : facturable ou Semos. Il en
# manquait une troisième nuance, que Semisto veut enregistrer depuis qu'elle
# facture au forfait — les heures passées AU-DELÀ de ce que le client a acheté.
# Ce n'est ni du bénévolat ni du Semos : c'est du facturable qui dépasse.
#
# D'où la forme : un drapeau À CÔTÉ de `billable`, et non une troisième valeur
# d'un même champ. « Hors forfait » est une QUALITÉ d'une heure facturable, pas
# son contraire — les rapports le disent en ligne séparée sans jamais sortir ces
# heures du total facturable (décision Michael, 2026-09-15).
#
# L'invariant est écrit DEUX FOIS, et c'est délibéré : au modèle pour que le
# refus porte une phrase française sous le champ, et ICI pour qu'aucun chemin
# — console, import, requête forgée — ne pose une heure Semos « hors forfait ».
# Une contrainte de base est la seule garde qu'un `update_column` ne contourne
# pas.
class AddBeyondPackageToTimesheets < ActiveRecord::Migration[8.1]
  def change
    add_column :timesheets, :beyond_package, :boolean, default: false, null: false

    # Pas de backfill (ISC-1242) : le défaut `false` dit exactement la vérité des
    # lignes existantes — personne n'a jamais déclaré d'heure hors forfait.
    add_check_constraint :timesheets, "NOT beyond_package OR billable",
                         name: "timesheets_beyond_package_requires_billable"
  end
end
