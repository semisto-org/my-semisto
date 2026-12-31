# Administratio — la CAISSE du hub : carte de solde + derniers mouvements + saisie
# rapide d'un mouvement d'espèces. La caisse est le compte `cash` (créé à la demande).
#
# La page est l'écran React (`/app/administration/cash`, API `my/administration/cash`) : solde, saisie
# rapide, mouvements de l'exercice, totaux, correction en ligne et tiroir. La structure (celle du hub, la
# structure par défaut sinon, jamais celle d'un autre hub) et l'exercice (celui de la barre, ou « tous »)
# sont ceux que la v1 AURAIT affichés. Les gestes (POST, PATCH, DELETE de `transactions`) restent servis.
class Administratio::CaisseController < Administratio::BaseController
  def show
    # #405 — une caisse PAR structure : l'écran en regarde une à la fois (défaut du
    # hub si rien n'est demandé), et n'affiche le sélecteur que s'il y en a plusieurs.
    set_structure_filter(required: true)
    redirects_to_react(structure_id: @filter_structure.id, fiscal_year: fiscal_year_year || Administratio::FiscalYearScope::ALL)
  end
end
