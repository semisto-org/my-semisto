# #1224 — ATTENDRE QUE LA PRÉFÉRENCE DE CALQUES SOIT RANGÉE, SANS DORMIR.
#
# Les préférences de calques de l'éditeur Conception sont GROUPÉES côté client
# (`app/javascript/conceptio_preferences.js`, ISC-1217) : le geste peint l'écran
# tout de suite, l'écriture serveur part après un silence. Un banc qui recharge
# la page dans la foulée du geste courait donc contre cette minuterie — et la
# perdait, machine rapide et banc isolé. C'est le défaut de #1224.
#
# Le remède n'est pas d'attendre plus longtemps, c'est d'OBSERVER. Le magasin
# tient depuis #1224 un état de rangement lisible du dehors
# (`window.conceptioRangement`) : combien d'écritures le serveur a acquittées
# depuis le chargement de la page, et s'il reste quelque chose à ranger. Le banc
# lit cet état au lieu de parier sur une durée.
module ConceptioPrefsTestHelper
  # Attend que tout ce que la page avait à ranger soit acquitté par le serveur :
  # au moins `minimum` écriture(s) acquittée(s) ET plus rien en attente (ni delta
  # accumulé, ni minuterie armée, ni requête en vol). C'est la condition exacte
  # sous laquelle un rechargement peut affirmer quelque chose sur la persistance.
  #
  # Le seuil d'abandon est celui d'`attendre_en_base!` (`ATTENTE_SERVEUR`) : il
  # n'est pas redéclaré ici, un seuil recopié est un seuil qui diverge (#1042).
  def attendre_les_prefs_rangees!(minimum: 1)
    attendre_en_base!("aucune préférence de calques n'est arrivée au serveur") do
      page.evaluate_script(<<~JS)
        (() => {
          const r = window.conceptioRangement
          return !!(r && r.rangees >= #{minimum} && !r.enAttente())
        })()
      JS
    end
  end
end
