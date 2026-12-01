# Administratio — la CAISSE du hub : carte de solde + derniers mouvements + saisie
# rapide d'un mouvement d'espèces. La caisse est le compte `cash` (créé à la demande).
class Administratio::CaisseController < Administratio::BaseController
  def show
    # #405 — une caisse PAR structure : l'écran en regarde une à la fois (défaut du
    # hub si rien n'est demandé), et n'affiche le sélecteur que s'il y en a plusieurs.
    set_structure_filter(required: true)
    @caisse = CashAccount.caisse_for(current_hub, structure: @filter_structure)
    # 2026-10-22 — les mouvements de l'exercice de la barre ; le solde reste le solde.
    @movements = par_exercice(@caisse.transactions).recent.limit(50)
    @transaction = @caisse.transactions.new(date: Date.current, direction: "out", amount_cents: nil) # #252 — montant vide (le défaut DB 0 préremplissait « 0.0 »)
  end
end
