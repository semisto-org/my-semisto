module Public
  # 2026-12-15 (Michael) : l'OFFRE ENTREPRISES des bons-cadeaux Academy.
  #
  #   new / create : `/gift-vouchers/:hub/business`, la commande de bons en
  #                  nombre (combien de chaque type, une place ou duo), les
  #                  coordonnées de facturation, une illustration, un mot et le
  #                  logo de l'entreprise. Écriture dédiée sous CSRF, débit borné
  #                  et pot de miel ; les prix viennent TOUJOURS des types de bon
  #                  et du palier de remise du hub. La facture part ensuite
  #                  (`GiftVoucherOrderInvoiceJob`), pas dans cette requête.
  #   vat_lookup   : `/gift-vouchers/:hub/business/vat-lookup?vat=`, le numéro
  #                  de TVA saisi → registre VIES (validité, nom, adresse du
  #                  siège) et présence sur Peppol, pendant la frappe (Michael,
  #                  2026-12-15 : « éviter toute erreur à l'envoi via Peppol »).
  #                  Données publiques, mises en cache, débit borné.
  #   show / pdf   : `/gift-vouchers/orders/:token`, le suivi de la commande par
  #                  son jeton ; les codes et le PDF des bons seulement une fois
  #                  la facture payée. 404 plat sinon.
  class GiftVoucherOrdersController < ActionController::Base
    layout "public"
    helper AdministratioHelper # eur_cents
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_hub, only: %i[new create vat_lookup]
    before_action :load_order, only: %i[show pdf]
    rate_limit to: 5, within: 10.minutes, only: :create,
      with: -> { redirect_to public_gift_voucher_business_path(@hub.slug), alert: t("gift_vouchers.public.too_many") }
    rate_limit to: 20, within: 1.minute, only: :vat_lookup, with: -> { head :too_many_requests }

    def new
      @order = GiftVoucherOrder.new(illustration: "fete", country: "BE")
      @quantities = {}
    end

    def create
      # Pot de miel : un robot remplit tout, une personne ne voit pas ce champ.
      return redirect_to(public_gift_voucher_business_path(@hub.slug)) if params[:website].present?

      @quantities = quantities
      @order = GiftVoucherOrder.place!(hub: @hub, items: items(@quantities), logo: form_params[:logo].presence, **order_attributes)
      GiftVoucherOrderMailer.received(@order).deliver_later
      GiftVoucherOrderInvoiceJob.perform_later(@order)
      redirect_to public_gift_voucher_order_path(@order.access_token, from: "order")
    rescue ActiveRecord::RecordInvalid => e
      @order = e.record.is_a?(GiftVoucherOrder) ? e.record : GiftVoucherOrder.new(order_attributes)
      flash.now[:alert] = t("gift_vouchers.public.invalid")
      render :new, status: :unprocessable_entity
    rescue GiftVoucherOrder::Refused => e
      @order = GiftVoucherOrder.new(order_attributes)
      flash.now[:alert] = e.message
      render :new, status: :unprocessable_entity
    end

    def vat_lookup
      data = VatLookup.call(params[:vat])
      return head :unprocessable_entity unless data
      render json: data.slice(:vat_number, :found, :name, :street, :postal_code, :city, :country, :peppol)
    end

    def show
      @invoice = @order.sales_invoice if @order.sales_invoice&.issued?
      @vouchers = @order.paid? ? @order.gift_vouchers.includes(:kind, :promo_code).to_a : []
    end

    # Le PDF de tous les bons (une page par bon), ou d'un seul (`?code=`).
    def pdf
      return head(:not_found) unless @order.paid?

      vouchers = @order.gift_vouchers.includes(:kind).to_a
      if params[:code].present?
        vouchers = vouchers.select { |v| v.code == params[:code].to_s }
        return head(:not_found) if vouchers.empty?
      end
      filename = vouchers.one? && params[:code].present? ? "bon-cadeau-#{vouchers.first.code}.pdf" : GiftVoucherPdf.order_filename(@order)
      send_data GiftVoucherPdf.render_many(vouchers), filename: filename, type: "application/pdf", disposition: "attachment"
    end

    private

    # { "12" => { "1" => "5", "2" => "0" } } : bons par type et par nombre de places.
    def quantities
      raw = params.dig(:order, :items)
      return {} unless raw.respond_to?(:to_unsafe_h) || raw.is_a?(Hash)

      raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
      raw.to_h.each_with_object({}) do |(kind_id, by_places), acc|
        next unless by_places.is_a?(Hash)

        acc[kind_id.to_s] = by_places.to_h.slice("1", "2").transform_values { |q| [ q.to_i, 0 ].max }
      end
    end

    def items(quantities)
      quantities.flat_map do |kind_id, by_places|
        by_places.map { |places, quantity| { kind_id: kind_id, places: places, quantity: quantity } }
      end
    end

    def order_attributes
      p = form_params
      {
        company_name: p[:company_name], vat_number: p[:vat_number], street: p[:street], postal_code: p[:postal_code],
        city: p[:city], country: p[:country], contact_name: p[:contact_name], contact_email: p[:contact_email],
        message: p[:message], illustration: p[:illustration].presence_in(GiftVoucher::ILLUSTRATIONS) || "fete"
      }
    end

    def form_params
      params.fetch(:order, {}).permit(:company_name, :vat_number, :street, :postal_code, :city, :country,
                                      :contact_name, :contact_email, :message, :illustration, :logo)
    end

    def load_hub
      @hub = Hub.find_by(slug: params[:hub])
      @kinds = @hub ? @hub.gift_voucher_kinds.active.includes(:training_type).to_a : []
      head(:not_found) if @kinds.empty?
    end

    def load_order
      @order = GiftVoucherOrder.find_by(access_token: params[:token].to_s)
      head(:not_found) if @order.nil? || @order.cancelled?
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
