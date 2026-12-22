module Public
  # Academio — PAIEMENT EN LIGNE (non authentifié). Chemin d'ÉCRITURE dédié : il
  # N'hérite PAS de Public::BaseController (lecture seule) ni de la pile authentifiée.
  # La sécurité tient à : `pay_token` non devinable (adresse UN paiement), CSRF via le
  # formulaire pour `checkout`, et aucune donnée d'un autre inscrit exposée.
  #
  # `show`     — page de paiement : activité + montant + choix du mode (Bancontact,
  #              carte, virement) ; états payé / en traitement / rien à régler.
  # `checkout` — crée une session Stripe Checkout avec le mode choisi et redirige
  #              vers la page hébergée Stripe (même flux que le formulaire
  #              d'inscription — un seul chemin de paiement).
  #
  # Se dégrade proprement si Stripe n'est pas configuré (`Stripe.configured?` → la page
  # affiche « paiement bientôt disponible », `checkout` renvoie sur la page).
  class PaymentsController < ActionController::Base
    include StripeCheckoutRedirect
    layout "public"
    helper AdministratioHelper # eur_cents pour formater les montants
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_payment

    def show
      # P3 — le titre dépend du payable : nom d'activité (Academy) ou libellé de
      # cotisation (Payment#description couvre les deux registres).
      @fee = @payment.payable if @payment.payable.is_a?(MembershipFee)
      @title = @payment.membership? ? @payment.description : @payment.participant&.bucket&.name
      # 2026-12-09 : un bon-cadeau Academy : son libellé, et quand il partira.
      @gift_voucher = @payment.payable if @payment.payable.is_a?(GiftVoucher)
      @title = @gift_voucher.description if @gift_voucher
      @stripe_configured = Stripe.configured?
      # Retour de Stripe Checkout : le webhook peut arriver après le navigateur —
      # la vue affiche « en traitement » et se rafraîchit tant que c'est pending.
      @from_stripe = params[:from] == "stripe"
      # Paiement en plusieurs fois (2026-12-16) : payer une mensualité par ce
      # lien enregistre le moyen choisi pour les suivantes ; un prélèvement SEPA
      # déjà en cours ne se paie pas une seconde fois.
      @self_service_plan = @payment.payment_installment&.payment_plan&.then { |p| p if p.self_service? }
      @debit_in_flight = @payment.payment_installment&.debit_status == "processing" && !@payment.paid?
      load_membership_recap if @fee && @payment.paid?
      # 2026-12-22 : un virement déjà validé chez Stripe attend ses fonds. La page
      # redonne l'IBAN et la référence reçus, au lieu de proposer un nouveau
      # virement (qui créerait un second IBAN pour la même inscription).
      if @payment.payable? && @payment.stripe_checkout_session_id.present? && @stripe_configured
        state = Academio::CheckoutState.for(@payment)
        @transfer = state.instructions if state.awaiting_transfer?
        @transfer_pending = state.awaiting_transfer?
      end
    end

    def checkout
      return head(:not_found) unless @payment.payable?
      return redirect_to(public_payment_path(@payment.pay_token)) if @payment.payment_installment&.debit_status == "processing"
      unless Stripe.configured?
        return redirect_to(public_payment_path(@payment.pay_token), alert: t("public.payment.error"))
      end

      session = @payment.start_checkout!(
        method: params[:payment_method].to_s,
        success_url: public_payment_url(@payment.pay_token, from: "stripe"),
        cancel_url: public_payment_url(@payment.pay_token)
      )
      # On sort du site vers Stripe — seulement vers un hôte Stripe
      # (StripeCheckoutRedirect), sinon on retombe sur notre page d'erreur.
      if session && stripe_checkout_url?(session.url)
        redirect_to session.url, allow_other_host: true
      else
        redirect_to public_payment_path(@payment.pay_token), alert: t("public.payment.error")
      end
    end

    private

    # Cotisation réglée — de quoi fermer la boucle sur la page elle-même, sans faire
    # attendre l'email : jusqu'à QUAND l'adhésion est en ordre, et par quelle adresse
    # ouvrir My Semisto. Même source que MembershipMailer#payment_confirmation
    # (`MemberEnrollment#paid_through`, le max des cotisations PAYÉES) pour que la page
    # et l'email ne puissent jamais annoncer deux dates différentes ; repli sur la
    # période de cette cotisation si l'adhésion n'en a aucune (paiement encodé hors
    # cotisation). L'adresse est celle du membre — c'est l'identifiant de connexion
    # au portail (OTP par email), donc la seule qui ouvre la porte.
    def load_membership_recap
      enrollment  = @fee.member_enrollment
      @paid_through   = enrollment.paid_through || @fee.ends_on
      @member_email   = enrollment.member.email.presence
      @structure_name = @fee.structure&.name.presence || @fee.hub.name
      @my_semisto_url = MySemisto::Routing.home_url
    end

    def load_payment
      @payment = Payment.find_by(pay_token: params[:token])
      head(:not_found) unless @payment
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
