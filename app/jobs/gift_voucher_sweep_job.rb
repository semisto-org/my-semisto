# 2026-12-09, LES BONS-CADEAUX QUI DOIVENT PARTIR, ET CEUX QU'IL FAUT RAPPELER.
#
# Toutes les 5 minutes (comme les brouillons programmés) : chaque bon payé dont
# l'heure d'envoi est passée part chez son ou sa bénéficiaire. Une fois par
# passage, les bons livrés qui arrivent à deux mois de leur échéance avec une
# place encore libre reçoivent leur rappel, une seule fois (`reminded_at`),
# sauf ceux d'une commande entreprise (2026-12-15).
# Idempotent : `GiftVoucher#deliver!` ne livre qu'un bon payé, sous verrou.
class GiftVoucherSweepJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current)
    GiftVoucher.due(now).find_each { |voucher| voucher.deliver!(now: now) }

    horizon = now.to_date + GiftVoucher::REMINDER_BEFORE
    # Les bons d'une commande entreprise n'ont pas de rappel : la personne de
    # contact les a distribués, elle ne sait plus qui tient lequel.
    GiftVoucher.where(status: "delivered", reminded_at: nil, gift_voucher_order_id: nil)
               .where(expires_on: now.to_date..horizon)
               .includes(:promo_code, :kind)
               .find_each do |voucher|
      next if voucher.remaining_places.zero?

      voucher.update_columns(reminded_at: now)
      GiftVoucherMailer.reminder(voucher).deliver_later
    end
  end
end
