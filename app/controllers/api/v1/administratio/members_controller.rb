module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — les gestes de l'écran Administratio ›
      # Membres (Epic #355) : ajout manuel, changement de type daté, compte
      # utilisateur, cotisation marquée payée, promotion de contacts, et les trois
      # ENVOIS EN MASSE (campagne de cotisation, conversion des adhésions offertes
      # en deux temps).
      #
      # Mêmes gardes que l'écran : le scope `administratio` (recoupé au grant du
      # porteur à chaque requête, ISC-372) et le hub courant. Les gestes de masse
      # (promotion, envois) sont réservés aux admins du hub (A17), à l'écran
      # comme ici ; les gestes sur UN membre suivent l'écran, sans être admin. `:id` est une ADHÉSION (MemberEnrollment) du
      # hub, comme à l'écran. Chaque geste appelle la même méthode de modèle ou de
      # service que le contrôleur web ; les envois en masse sont idempotents par
      # construction (le marqueur vit sur l'adhésion ou la cotisation), une
      # relance n'envoie rien deux fois.
      class MembersController < BaseController
        before_action :set_enrollment, only: %i[change_type create_user_account mark_fee_paid send_fee_reminder update_registry]
        # A17 (sécurité) : la promotion de contacts et les trois envois en masse
        # écrivent à des dizaines de personnes au nom de l'ASBL (et la promotion
        # ouvre une adhésion) : admins du hub, comme à l'écran (v1 et v2).
        GESTES_DE_MASSE = %i[promote_contacts fee_campaign conversion_value_emails conversion_invitations].freeze
        before_action :require_api_admin!, only: GESTES_DE_MASSE

        # POST /administratio/members — nom + email → Member global (créé ou
        # retrouvé) + adhésion dans le hub.
        def create
          enrollment = MemberEnrollment.enroll!(
            hub: current_hub, email: params.require(:email), name: params[:name],
            membership_type: params[:membership_type].presence || "adherent", joined_on: params[:joined_on]
          )
          render json: MemberEnrollmentResource.new(enrollment).serialize, status: :created
        end

        # PATCH /administratio/members/:id/change_type — journalisé à la date effective.
        def change_type
          effective_on = params[:effective_on].presence || Date.current
          @enrollment.change_type!(params.require(:membership_type), effective_on: effective_on.to_date)
          render json: MemberEnrollmentResource.new(@enrollment.reload).serialize
        rescue Date::Error
          render_error("invalid", :unprocessable_content, messages: [ "effective_on : date invalide (YYYY-MM-DD)" ])
        end

        # POST /administratio/members/:id/create_user_account — compte Terranova +
        # accès membre au hub + email de connexion (tu en période calme, ISC-614).
        def create_user_account
          user = @enrollment.create_user_account!
          return render_error("already_user", :unprocessable_content) if user.nil?

          render json: { user: { id: user.id, email_address: user.email_address, name: user.full_name },
                         email_sent: !user.quiet_email? }, status: :created
        end

        # PATCH /administratio/members/:id/mark_fee_paid — un virement est arrivé hors
        # Stripe : la plus ancienne cotisation `pending` passe `paid` (source
        # `paid_manual`) à la date saisie, par le chemin unique MembershipFee#mark_paid!.
        def mark_fee_paid
          fee = @enrollment.next_pending_fee
          return render_error("no_pending_fee", :unprocessable_content) if fee.nil?

          paid_on = params[:paid_on].presence || Date.current.to_s
          # ISO 8601 strict : Date.parse lirait « 3 » comme le 3 du mois courant.
          fee.mark_paid!(on: Date.iso8601(paid_on).in_time_zone, source: "paid_manual")
          render json: { fee: { id: fee.id, status: fee.status, source: fee.source, paid_at: fee.paid_at,
                                amount_cents: fee.amount_cents, starts_on: fee.starts_on, ends_on: fee.ends_on } }
        rescue Date::Error
          render_error("invalid", :unprocessable_content, messages: [ "paid_on : date invalide (YYYY-MM-DD)" ])
        end

        # POST /administratio/members/:id/send_fee_reminder — rappel de cotisation
        # pour CE membre (lien de paiement de la plus ancienne cotisation `pending`).
        # Chemin unique : MembershipFee#send_reminder!.
        def send_fee_reminder
          fee = @enrollment.next_pending_fee
          return render_error("no_reminder", :unprocessable_content) unless fee&.send_reminder!

          render json: { fee: { id: fee.id, amount_cents: fee.amount_cents, starts_on: fee.starts_on,
                                ends_on: fee.ends_on, requested_at: fee.requested_at, reminded_at: fee.reminded_at } }
        end

        # POST /administratio/members/promote_contacts — contacts du hub (email requis,
        # pas déjà membres) → adhérents, cotisation offerte ; `send_welcome` envoie
        # l'email de bienvenue. Chemin unique : Contact#promote_to_member!.
        def promote_contacts
          contacts = Contact.promotable_to_membership(current_hub).where(id: Array(params[:contact_ids]))
          send_welcome = ActiveModel::Type::Boolean.new.cast(params[:send_welcome]) == true

          promoted = contacts.count { |contact| contact.promote_to_member!(send_welcome: send_welcome) }
          return render_error("none_promoted", :unprocessable_content) if promoted.zero?

          render json: { promoted: promoted }
        end

        # POST /administratio/members/fee_campaign — campagne « demande de cotisation
        # 2026 » (envoi en masse, idempotent).
        def fee_campaign
          render json: { sent: MembershipFeeCampaign.new(current_hub).send! }
        end

        # POST /administratio/members/conversion_value_emails — #413, envoi n°1 (email
        # de valeur, aucun montant ; idempotent).
        def conversion_value_emails
          render json: { sent: OfferedMembershipConversion.new(current_hub).send_value_emails! }
        end

        # POST /administratio/members/conversion_invitations — #413, envoi n°2
        # (invitation volontaire + lien de paiement, 7 jours après l'email de valeur).
        def conversion_invitations
          render json: { sent: OfferedMembershipConversion.new(current_hub).send_invitations! }
        end

        # PATCH /administratio/members/:id/update_registry — le registre des
        # membres (gouvernance, priorité 4) : `address` (domicile du membre),
        # `left_on` + `leave_reason` (sortie datée ; left_on vide = membre).
        def update_registry
          MemberEnrollment.transaction do
            @enrollment.member.update!(address: params[:address].to_s.strip) if params.key?(:address)
            if params.key?(:left_on)
              left_on = params[:left_on].presence
              @enrollment.update!(left_on: left_on, leave_reason: left_on ? params[:leave_reason] : nil)
            end
          end
          render json: MemberEnrollmentResource.new(@enrollment.reload).serialize
        end

        private

        def set_enrollment
          @enrollment = current_hub.member_enrollments.find(params[:id])
        end
      end
    end
  end
end
