# « D'où vient ce chiffre ? » (CA du 2026-10-26) : le détail de chaque montant
# calculé de la lentille Finances, survolé puis cliqué (`financio/_calcul`).
#
# Les détails eux-mêmes vivent dans `Financio::Calculations`, hors de la vue, pour
# que l'API de l'écran v2 serve les mêmes. Ce module les rend : chaque
# `calcul_*` d'une vue y est délégué, avec la structure choisie de l'écran.
module FinancioCalculationsHelper
  # Le montant `valeur` (le bloc) devient survolable et cliquable.
  def financio_calculation(calculation, align: :right, testid: nil, &block)
    render "financio/calcul", calcul: calculation, valeur: capture(&block), align: align, testid: testid
  end

  # Hors de la lentille (le reporting du Design Labs Dashboard), pas de structure.
  def financio_calculations
    @financio_calculations ||= Financio::Calculations.new(structure_param: (structure_param if respond_to?(:structure_param)))
  end

  delegate :calcul_disponible, :calcul_autonomie, :calcul_resultat, :calcul_encours, :calcul_projection, :calcul_total_ledger, :calcul_resultat_ledger, :calcul_categorie, :calcul_personne, :calcul_pole_recettes, :calcul_pole_depenses, :calcul_pole_contribution, :calcul_pole_par_heure, :calcul_marche, :calcul_resultat_poles, :calcul_dl_encaisse, :calcul_dl_heures, :calcul_dl_solde, :calcul_dl_par_heure, :calcul_formation, :calcul_m2, :financio_m2_amount, :calcul_km_cout,
           to: :financio_calculations
end
