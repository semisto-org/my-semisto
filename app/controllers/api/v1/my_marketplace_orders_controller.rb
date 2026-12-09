module Api
  module V1
    # v2 : les échanges de la marketplace des membres, jumeau de
    # `MySemisto::MarketplaceOrdersController`, garde pour garde :
    #   GET   my/marketplace/exchanges                 « Mes échanges » ;
    #   GET   my/marketplace/exchanges/:id             un échange (acheteur ou vendeur seulement) ;
    #   POST  my/marketplace/listings/:id/exchanges    « Je prends » ;
    #   PATCH my/marketplace/exchanges/:id/accept      le vendeur (le stock est réservé) ;
    #   PATCH my/marketplace/exchanges/:id/refuse      le vendeur ;
    #   PATCH my/marketplace/exchanges/:id/cancel      l'un ou l'autre, avant « Reçu » ;
    #   PATCH my/marketplace/exchanges/:id/receive     l'acheteur, en Semos : le transfert part ;
    #   POST  my/marketplace/exchanges/:id/pay         l'acheteur, en don : Stripe Checkout, comme la v1.
    # `my/marketplace/orders` reste l'API en lecture des jetons
    # (`MarketplaceOrdersController`, sa forme, ses filtres, son hub) : l'écran
    # v2 a ses propres chemins, il ne la masque pas.
    # Réservé aux membres de l'association. Écrire est un geste de l'écran
    # (`require_screen!`), jamais en prise d'identité.
    #
    # « Reçu » en Semos ne part qu'une fois, comme l'envoi de Semos (#142) :
    # l'écran envoie une clé `Idempotency-Key` par formulaire ; le transfert et
    # la clé (`SemosTransferRequest`) s'écrivent dans la même transaction ; un
    # rejeu rend le premier résultat sans rien écrire, et celui qui perd la
    # course (refusé par le verrou de l'échange ou le plancher) relit sa clé.
    # L'email au vendeur part après le commit (`Semos::Transfer.notify`).
    class MyMarketplaceOrdersController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :set_page
      before_action :require_writer!, except: %i[index show]
      before_action :set_order, except: %i[index create]

      def index
        render json: { marketplace_orders: @page.index_json }
      end

      def show
        render json: { marketplace_order: @page.show_json(@order, paid: params[:paid].present?) }
      end

      def create
        listing = MarketplaceListing.visible_to(@member).find_by(id: params[:listing_id])
        return render_error("not_found", :not_found) unless listing

        order = MarketplaceOrder.request!(listing: listing, buyer: @member, quantity: params[:quantity],
                                          payment_kind: params[:payment_kind], message: params[:message],
                                          starts_on: params[:starts_on], ends_on: params[:ends_on])
        render json: { marketplace_order: { id: order.id, message: t("flash.requested", name: listing.member.display_name) } }, status: :created
      rescue MarketplaceOrder::Refused => e
        render_error("order_refused", :unprocessable_content, **{ message: e.message.upcase_first, field: e.field }.compact)
      end

      def accept = seller_gesture { @order.accept!(note: params[:seller_note]) }
      def refuse = seller_gesture { @order.refuse!(note: params[:seller_note]) }

      def cancel
        act { @order.cancel!(by: @member) }
      end

      def receive
        return render_error("not_found", :not_found) unless @order.buyer?(@member)
        key = request.headers["Idempotency-Key"].to_s
        unless key.match?(SemosTransferRequest::KEY_FORMAT)
          return render_error("idempotency_key_required", :unprocessable_content, message: I18n.t("my_semisto.semos_transfers.idempotency_key_required"))
        end
        return replay(key) if SemosTransferRequest.previous(@member, key)

        ActiveRecord::Base.transaction do
          @order.receive_with_semos!
          SemosTransferRequest.create!(member: @member, key: key, semos_entry: @order.semos_entry)
        end
        done("receive")
      rescue ActiveRecord::RecordNotUnique
        replay(key)
      rescue MarketplaceOrder::Refused, ::Semos::Ledger::Error => e
        # Un rejeu concurrent : le premier « Reçu » a commité pendant qu'il
        # attendait le verrou de l'échange. Sa réponse est la sienne.
        return replay(key) if key.present? && SemosTransferRequest.previous(@member, key)
        render_error("order_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      # Comme la v1 : le don se paie à Semisto par Stripe Checkout, et le retour
      # se fait sur la page v1 de l'échange (même `success_url`, même webhook).
      def pay
        return render_error("not_found", :not_found) unless @order.buyer?(@member)
        payment = @order.donation_payment!
        method = params[:method].presence_in(%w[bancontact card]) || "bancontact"
        url = MySemisto::Routing.marketplace_url("/orders/#{@order.id}")
        session = payment.start_checkout!(method: method, success_url: "#{url}?paid=1", cancel_url: url)
        return render_error("payment_unavailable", :service_unavailable, message: t("flash.payment_unavailable")) unless session&.url

        render json: { marketplace_order: { id: @order.id, checkout_url: session.url } }
      rescue MarketplaceOrder::Refused => e
        render_error("order_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      private

      def set_page
        return if performed?
        @member = current_member
        return render_error("not_a_member", :forbidden) unless @member&.asbl_member?
        @page = MarketplaceOrderPage.new(@member)
      end

      def require_writer!
        return if performed?
        require_screen!
        return if performed?
        render_error("impersonation_refused", :forbidden, message: I18n.t("marketplace.impersonation_refused")) if impersonating?
      end

      def set_order
        return if performed?
        @order = @page.find(params[:id])
        render_error("not_found", :not_found) unless @order
      end

      def seller_gesture(&)
        return render_error("not_found", :not_found) unless @order.seller?(@member)
        act(&)
      end

      def act
        yield
        done(action_name)
      rescue MarketplaceOrder::Refused => e
        render_error("order_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      def done(flash_key)
        @order.reload
        # `flash` : la phrase de la v1 après le geste (`message` est le mot de l'acheteur).
        render json: { marketplace_order: @page.show_json(@order).merge(flash: t("flash.#{flash_key}")) }
      end

      # Le premier résultat d'une clé déjà servie : seulement si c'est bien le
      # « Reçu » de CET échange.
      def replay(key)
        previous = SemosTransferRequest.previous(@member, key)
        @order.reload
        unless previous && previous.semos_entry_id == @order.semos_entry_id
          return render_error("idempotency_key_reused", :conflict)
        end
        done("receive")
      end

      def t(key, **opts) = I18n.t("marketplace.orders.#{key}", **opts)
    end
  end
end
