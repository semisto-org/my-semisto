module Public
  # Adhésion en autonomie (2026-10-14) — DEVENIR MEMBRE sans intermédiaire. Page
  # publique non authentifiée, `/join/:hub` : nom + e-mail + niveau + mode de
  # paiement → Stripe Checkout. L'adhésion, la cotisation et l'e-mail de bienvenue
  # naissent au paiement confirmé (MembershipApplication#handle_payment_paid!).
  #
  # Chemin d'ÉCRITURE dédié, comme l'inscription et /payer : il n'hérite ni de
  # Public::BaseController (lecture seule) ni de la pile authentifiée. La sécurité
  # tient à : CSRF via le formulaire, montant TOUJOURS tiré du barème (jamais du
  # formulaire), aucune donnée d'un autre membre exposée, et un débit borné.
  #
  # Le hub est désigné par son slug — jamais codé en dur. Un hub n'a de page que
  # s'il a un barème adhérent en vigueur (Administratio › Barèmes) : sans montant,
  # pas d'adhésion en ligne, 404 plat.
  class MembershipsController < ActionController::Base
    include StripeCheckoutRedirect

    layout "public"
    helper AdministratioHelper # eur_cents pour formater les montants
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_hub
    rate_limit to: 10, within: 10.minutes, only: :create,
      with: -> { redirect_to public_membership_path(@hub.slug), alert: t("public.membership.too_many") }

    def show
      @application = MembershipApplication.new(level: params[:niveau].presence_in(MembershipApplication::LEVELS.keys) || "graine")
    end

    def create
      @application = resume_or_submit
      payment = @application.pending_payment
      return redirect_to(public_payment_path(payment.pay_token)) unless Stripe.configured?

      session = payment.start_checkout!(
        method: form_params[:payment_method].to_s,
        success_url: public_payment_url(payment.pay_token, from: "stripe"),
        cancel_url: public_payment_url(payment.pay_token)
      )
      if session && stripe_checkout_url?(session.url)
        redirect_to session.url, allow_other_host: true
      else
        # Stripe a refusé : la demande reste valide, sa page de paiement propose
        # les trois modes.
        redirect_to public_payment_path(payment.pay_token), alert: t("public.payment.error")
      end
    rescue ActiveRecord::RecordInvalid => e
      @application = e.record.is_a?(MembershipApplication) ? e.record : MembershipApplication.new(form_params.slice(:name, :email, :level))
      flash.now[:alert] = t("public.membership.invalid")
      render :show, status: :unprocessable_entity
    end

    private

    # Re-soumettre le formulaire (Bancontact abandonné, niveau changé) est un
    # parcours légitime : on reprend la demande EN ATTENTE de cette adresse plutôt
    # que d'en ouvrir une seconde avec un second paiement.
    def resume_or_submit
      existing = @hub.membership_applications.pending.find_by(email: form_params[:email].to_s.strip.downcase)
      return submit! unless existing&.pending_payment&.payable?

      level = form_params[:level].presence_in(MembershipApplication::LEVELS.keys) || existing.level
      amount = MembershipApplication.amounts_for(@rate)[level]
      MembershipApplication.transaction do
        existing.update!(name: form_params[:name], level: level, amount_cents: amount,
                         consented_at: consent? ? Time.current : nil)
        existing.pending_payment.update!(amount_cents: amount)
      end
      existing
    end

    def submit!
      MembershipApplication.submit!(hub: @hub, name: form_params[:name], email: form_params[:email],
                                    level: form_params[:level], consent: form_params[:consent])
    end

    def consent? = form_params[:consent] == "1"

    def form_params
      params.fetch(:membership_application, {}).permit(:name, :email, :level, :consent, :payment_method)
    end

    def load_hub
      @hub = Hub.find_by(slug: params[:hub])
      @rate = @hub && MembershipApplication.base_rate_for(@hub)
      return head(:not_found) unless @rate

      @amounts = MembershipApplication.amounts_for(@rate)
      @structure_name = @rate.structure&.name.presence || @hub.name
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
