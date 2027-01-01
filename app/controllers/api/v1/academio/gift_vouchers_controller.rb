module Api
  module V1
    module Academio
      # 2026-12-09 : les gestes de l'équipe sur un bon-cadeau, grant `academio`.
      #   deliver : envoyer maintenant un bon payé dont l'envoi était programmé ;
      #   resend : send a valid voucher's e-mails again, 409
      #             `gift_voucher_not_resendable` otherwise ;
      #   cancel : annuler un bon (commande abandonnée, remboursement décidé),
      #             409 `gift_voucher_used` dès qu'une place a servi. Le
      #             remboursement Stripe éventuel reste un geste de l'Administratif.
      class GiftVouchersController < BaseController
        def deliver
          voucher = find_voucher
          return render_error("gift_voucher_not_paid", :conflict) unless voucher.paid?

          voucher.deliver!
          render json: { gift_voucher: AcademyGiftVouchersResource.voucher(voucher.reload) }
        end

        def resend
          voucher = find_voucher
          return render_error("gift_voucher_not_resendable", :conflict) unless voucher.resend!

          render json: { gift_voucher: AcademyGiftVouchersResource.voucher(voucher) }
        end

        def cancel
          voucher = find_voucher
          voucher.cancel!
          render json: { gift_voucher: AcademyGiftVouchersResource.voucher(voucher.reload) }
        rescue GiftVoucher::Refused
          render_error("gift_voucher_used", :conflict)
        end

        private

        def find_voucher = Current.hub.gift_vouchers.find(params[:id])
      end
    end
  end
end
