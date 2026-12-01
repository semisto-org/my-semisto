# ISC-1512 — LA FRAÎCHEUR VIENT AVANT TOUT CHIFFRE.
#
# L'extraction du 23/09/2026 l'a montré sans ménagement : le dernier mouvement
# Triodos datait du 19 juillet. Un écran qui affiche une trésorerie de deux
# mois d'âge sans le dire détruit exactement la confiance qu'il devait bâtir.
# D'où ce petit objet, lu en tête de CHAQUE écran de la lentille.
#
# La référence est le dernier mouvement d'un compte à RELEVÉS — un compte
# bancaire qui porte un IBAN. La caisse vit à son rythme (on peut ne rien y
# toucher pendant un mois sans que les comptes soient en retard), et surtout
# un compte Stripe reçoit des paiements tout seul, chaque jour, même quand
# personne n'importe plus rien : mesuré en prod le 23/09/2026, Stripe au 22/09
# et Triodos au 19/07. Le plus récent des deux aurait déclaré « frais » des
# comptes vieux de deux mois. Sans aucun compte à IBAN, on se replie sur tous
# les comptes bancaires.
module Financio
  class Freshness
    STALE_AFTER_DAYS = 14

    def initialize(scope)
      @scope = scope
    end

    def self.statement_accounts(scope)
      banks = scope.cash_accounts.where(kind: "bank")
      with_iban = banks.where.not(iban: [ nil, "" ])
      with_iban.exists? ? with_iban : banks
    end

    def last_bank_movement_on
      @last_bank_movement_on ||= Transaction
        .where(cash_account_id: self.class.statement_accounts(@scope).select(:id))
        .maximum(:date)
    end

    def days_old = last_bank_movement_on && (@scope.today - last_bank_movement_on).to_i

    def known? = last_bank_movement_on.present?

    def stale? = known? && days_old > STALE_AFTER_DAYS
  end
end
