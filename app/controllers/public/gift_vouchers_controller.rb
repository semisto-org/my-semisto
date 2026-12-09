module Public
  # 2026-12-09 (Michael) : offrir une activité Semisto Academy.
  #
  # La page publique d'achat d'un bon-cadeau, pour un hub désigné par son slug
  # (comme `/join/:hub`). On choisit le bon (type d'activité, une place ou deux),
  # une illustration et un mot, à qui il part et quand, puis on paie par Stripe
  # Checkout (page de paiement partagée `/pay/:token`). Écriture dédiée sous
  # CSRF et débit borné ; le prix vient TOUJOURS du type de bon, jamais du
  # formulaire. 404 plat pour un hub sans bon en vente.
  class GiftVouchersController < ActionController::Base
    include StripeCheckoutRedirect

    layout "public"
    helper AdministratioHelper # eur_cents
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_hub
    rate_limit to: 10, within: 10.minutes, only: :create,
      with: -> { redirect_to public_gift_vouchers_path(@hub.slug), alert: t("gift_vouchers.public.too_many") }

    def show
      kind = @kinds.find { |k| k.id.to_s == params[:kind].to_s } || @kinds.first
      @voucher = GiftVoucher.new(kind: kind, places: 1, illustration: "fete", delivery: "now")
    end

    def create
      # Pot de miel : un robot remplit tout, une personne ne voit pas ce champ.
      return redirect_to(public_gift_vouchers_path(@hub.slug)) if params[:website].present?

      kind = @kinds.find { |k| k.id.to_s == form_params[:gift_voucher_kind_id].to_s }
      @voucher = GiftVoucher.order!(kind: kind, places: form_params[:places], **voucher_attributes)
      payment = @voucher.pending_payment
      return redirect_to(public_payment_path(payment.pay_token)) unless Stripe.configured?

      session = payment.start_checkout!(
        method: form_params[:payment_method].to_s,
        success_url: public_payment_url(payment.pay_token, from: "stripe"),
        cancel_url: public_payment_url(payment.pay_token)
      )
      if session && stripe_checkout_url?(session.url)
        redirect_to session.url, allow_other_host: true
      else
        redirect_to public_payment_path(payment.pay_token), alert: t("public.payment.error")
      end
    rescue ActiveRecord::RecordInvalid => e
      @voucher = e.record.is_a?(GiftVoucher) ? e.record : GiftVoucher.new(voucher_attributes)
      @voucher.kind ||= kind || @kinds.first
      flash.now[:alert] = t("gift_vouchers.public.invalid")
      render :show, status: :unprocessable_entity
    rescue GiftVoucher::Refused => e
      @voucher = GiftVoucher.new(voucher_attributes.merge(kind: @kinds.first))
      flash.now[:alert] = e.message
      render :show, status: :unprocessable_entity
    end

    private

    def voucher_attributes
      delivery = form_params[:delivery].presence_in(GiftVoucher::DELIVERIES) || "now"
      {
        buyer_name: form_params[:buyer_name], buyer_email: form_params[:buyer_email],
        recipient_name: form_params[:recipient_name],
        recipient_email: (form_params[:recipient_email] unless delivery == "buyer"),
        message: form_params[:message], illustration: form_params[:illustration].presence_in(GiftVoucher::ILLUSTRATIONS) || "fete",
        delivery: delivery, deliver_at: (parse_deliver_at if delivery == "scheduled")
      }
    end

    # « 2026-12-24T08:00 » saisi dans le fuseau du hub (Europe/Brussels).
    def parse_deliver_at
      Time.zone.parse(form_params[:deliver_at].to_s)
    rescue ArgumentError
      nil
    end

    def form_params
      params.fetch(:gift_voucher, {}).permit(:gift_voucher_kind_id, :places, :illustration, :message, :buyer_name, :buyer_email,
                                             :recipient_name, :recipient_email, :delivery, :deliver_at, :payment_method)
    end

    def load_hub
      @hub = Hub.find_by(slug: params[:hub])
      @kinds = @hub ? @hub.gift_voucher_kinds.active.includes(:training_type).to_a : []
      head(:not_found) if @kinds.empty?
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
