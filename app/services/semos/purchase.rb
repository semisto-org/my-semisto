module Semos
  # DÉPENSER SES SEMOS AUPRÈS D'UN PÔLE (epic #826 phase 7, D17, D19, D21, P33, P50, ISC-1607).
  #
  #   Semos::Purchase.buy!(member:, outlet:, quantity:)   # → le bon
  #   Semos::Purchase.honor!(redemption, actor:)          # le pôle l'a remis
  #   Semos::Purchase.cancel!(redemption, actor:)         # annulé avant remise
  #
  # Acheter, en une transaction :
  #   1. verrouiller le débouché (`FOR UPDATE`) : deux achats simultanés ne
  #      peuvent pas vendre ensemble la dernière place, ni dépasser ensemble le
  #      plafond annuel d'un membre ;
  #   2. vérifier qu'il est en vente, que la quantité tient dans le stock et
  #      dans le plafond (D19) ;
  #   3. poser l'écriture `purchase` membre → portefeuille du pôle (D21). Le
  #      registre vérifie lui-même le plancher, sous verrou (ISC-218), et refuse
  #      un portefeuille gelé ;
  #   4. émettre le bon et décrémenter le stock.
  #
  # La confirmation explicite (P33) et le refus en prise d'identité (P50) sont
  # le fait de l'écran : ce service suppose que la personne a dit oui.
  class Purchase
    class Refused < Ledger::Refused; end

    MAX_QUANTITY = 50

    class << self
      def buy!(member:, outlet:, quantity:)
        quantity = Integer(quantity, exception: false)
        raise Refused, I18n.t("semos.purchase.errors.quantity") unless quantity&.between?(1, MAX_QUANTITY)
        wallet = SemosAccount.wallet_of(member) or raise Refused, I18n.t("semos.wallet.errors.no_wallet")

        SemosEntry.transaction do
          outlet = lock_outlet!(outlet)
          raise Refused, I18n.t("semos.purchase.errors.other_hub") unless outlet.hub_id == wallet.hub_id
          raise Refused, I18n.t("semos.purchase.errors.not_on_sale") unless outlet.on_sale?
          check_limits!(outlet, member, quantity)

          amount = outlet.price_cents * quantity
          redemption = SemosRedemption.create!(
            hub_id: outlet.hub_id, outlet: outlet, member: member, account: wallet,
            title: outlet.title, quantity: quantity, unit_price_cents: outlet.price_cents, amount_cents: amount
          )
          label = I18n.t("semos.purchase.label", quantity: quantity, title: outlet.title, pole: outlet.pole.label, code: redemption.code)
          entry = Ledger.post!(debit: wallet, credit: SemosAccount.for_pole!(outlet.pole), amount_cents: amount,
                               kind: "purchase", source: redemption, source_label: label, memo: label, actor: member.user)
          redemption.update!(entry: entry)
          outlet.update!(stock: outlet.stock - quantity) unless outlet.stock.nil?
          issue_promo_codes!(redemption, outlet, member) if outlet.promo_voucher?
          redemption
        end
      end

      def honor!(redemption, actor:)
        redemption.with_lock do
          raise Refused, I18n.t("semos.purchase.errors.not_pending") unless redemption.pending?
          redemption.update!(status: "honored", honored_at: Time.current, honored_by: actor)
        end
        redemption
      end

      # Annuler un bon non remis : l'achat est contre-passé (visible dans les deux
      # historiques), le stock rendu. Un bon remis ne s'annule pas.
      def cancel!(redemption, actor:)
        SemosEntry.transaction do
          redemption.lock!
          raise Refused, I18n.t("semos.purchase.errors.not_pending") unless redemption.pending?
          raise Refused, I18n.t("semos.purchase.errors.promo_used") if redemption.promo_codes.any? { _1.uses_count.positive? }
          redemption.promo_codes.update_all(active: false)
          outlet = SemosOutlet.lock.find(redemption.outlet_id)
          Ledger.reverse!(redemption.entry, actor: actor,
                          memo: I18n.t("semos.purchase.cancelled_memo", title: redemption.title, code: redemption.code))
          redemption.update!(status: "cancelled", cancelled_at: Time.current, cancelled_by: actor)
          outlet.update!(stock: outlet.stock + redemption.quantity) unless outlet.stock.nil?
        end
        redemption
      end

      private

      # 2026-10-28 (Michael) — un bon « visite » : un code promo par unité, à
      # usage unique, d'un montant fixe en euros, pour toute activité du type
      # du débouché. Le code reprend celui du bon (SEMOS-AB12CD, -2, -3…).
      def issue_promo_codes!(redemption, outlet, member)
        (1..redemption.quantity).each do |n|
          PromoCode.create!(
            hub_id: outlet.hub_id, training_type: outlet.training_type, semos_redemption: redemption,
            code: [ "SEMOS", redemption.code, (n if redemption.quantity > 1) ].compact.join("-"),
            label: I18n.t("semos.purchase.promo_label", title: outlet.title, name: member.display_name),
            discount_kind: "amount", amount_cents: outlet.promo_amount_cents, max_uses: 1, active: true
          )
        end
      end

      # Le plafond commun se compte sur plusieurs débouchés : on les verrouille
      # TOUS, par id croissant (le même ordre pour tous les acheteurs, donc pas
      # d'interblocage), pour que deux achats sur deux débouchés du même pôle ne
      # dépassent pas ensemble le plafond d'un membre.
      def lock_outlet!(outlet)
        ids = outlet.reload.pole_wide_cap? ? outlet.cap_siblings.pluck(:id) : [ outlet.id ]
        SemosOutlet.where(id: ids | [ outlet.id ]).order(:id).lock.to_a.find { _1.id == outlet.id }
      end

      def check_limits!(outlet, member, quantity)
        if !outlet.stock.nil? && quantity > outlet.stock
          raise Refused, outlet.stock.zero? ? I18n.t("semos.purchase.errors.sold_out") : I18n.t("semos.purchase.errors.stock", count: outlet.stock)
        end
        return unless outlet.member_yearly_cap
        left = outlet.member_yearly_cap - outlet.units_taken_by(member)
        return if quantity <= left
        raise Refused, I18n.t("semos.purchase.errors.cap", cap: outlet.member_yearly_cap, count: [ left, 0 ].max)
      end
    end
  end
end
