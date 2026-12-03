module Api
  module V1
    # « Mon compte » v2 : les gestes qui touchent à l'accès au compte, ceux que
    # `AccountController` refuse à un jeton (voir son en-tête) : le mot de
    # passe, l'adresse principale, les adresses secondaires, le dépôt d'un
    # avatar et les jetons API personnels. Le miroir des gestes v1 de
    # `::AccountController`, toujours sur le compte de la personne connectée.
    #
    # Deux gardes, sur chaque action :
    #   - l'écran seulement (403 `screen_only`) : un jeton volé ne doit pas
    #     pouvoir se convertir en compte volé (changer le mot de passe ou
    #     l'adresse où part le lien de réinitialisation, émettre un jeton neuf) ;
    #   - pas sous impersonation pour un geste qui écrit (403
    #     `impersonation_refused`) : un superadmin qui voit l'écran de
    #     quelqu'un ne change ni ses portes d'entrée ni ses jetons.
    class AccountSecurityController < BaseController
      before_action { require_scope!(:projecto) }
      before_action :require_screen!
      before_action :refuse_impersonation!, except: :api_tokens

      # Dix essais du mot de passe actuel (mot de passe et adresse principale
      # confondus) par personne et par 3 minutes : la
      # session ouverte ne doit pas servir à le deviner. Même magasin que la
      # connexion par code (testable, `Rails.cache` en production).
      rate_limit to: 10, within: 3.minutes, only: %i[password email], store: LoginCode::Throttle, name: "mot_de_passe_compte",
                 by: -> { Current.user&.id }, with: -> { render_error("rate_limited", :too_many_requests) }

      # PATCH /account/password — {current_password, password, password_confirmation}.
      # La session courante reste ouverte ; toutes les AUTRES sont fermées : un
      # mot de passe changé parce qu'on le croit connu ne doit pas laisser
      # ouverte la session de qui le connaissait.
      def password
        return unless current_password_ok?
        if params[:password].blank?
          # has_secure_password n'exige la présence qu'à la création : un mot de
          # passe vide passerait sans rien changer.
          user.errors.add(:password, :blank)
          return refuse("invalid", field: "password")
        end
        return refuse("invalid", field: "password") unless user.update(params.permit(:password, :password_confirmation))

        user.sessions.where.not(id: Current.session&.id).destroy_all
        render json: { account: { id: user.id } }
      end

      # PATCH /account/email — {email_address, current_password} : l'adresse
      # principale. Plus strict que le profil v1 : c'est là que part le lien de
      # réinitialisation, donc la changer demande le mot de passe actuel.
      def email
        return unless current_password_ok?
        return refuse("invalid", field: "email_address") unless user.update(email_address: params.require(:email_address))

        render json: emails_json
      end

      # POST /account/emails — {email} : une adresse secondaire, et son lien de confirmation.
      def add_email
        member_email = member.secondary_emails.build(email: params.require(:email).to_s)
        unless member_email.save
          return render_error("invalid", :unprocessable_content, field: "email", messages: member_email.errors.full_messages)
        end

        member_email.send_confirmation!
        render json: emails_json, status: :created
      end

      def remove_email
        member_email.destroy!
        render json: emails_json
      end

      def resend_email
        member_email.send_confirmation! unless member_email.confirmed?
        render json: emails_json
      end

      def primary_email
        unless member_email.confirmed?
          return render_error("not_confirmed", :unprocessable_content, messages: [ I18n.t("adresses_secondaires.flash.not_confirmed") ])
        end

        member_email.make_primary!
        render json: emails_json
      end

      # POST /account/avatar — {avatar} : le `signed_id` d'un envoi direct réservé par MOI pour CE hub.
      def avatar
        blob = ApiDirectUpload.blob_for!(params.require(:avatar), user: user, hub: Current.hub)
        unless user.update(avatar: blob)
          return render_error("invalid_avatar", :unprocessable_content, messages: user.errors.full_messages)
        end

        render json: { avatar: true }
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
      end

      # GET /account/api_tokens — mes jetons, les accès que je peux leur donner, et ceux hors de ma portée.
      def api_tokens
        render json: tokens_json
      end

      # POST /account/api_tokens — {name, scopes}. Un jeton ne donne jamais plus
      # que son porteur (ISC-372) : on retient l'intersection avec ses droits
      # réels. Le secret ne se lit qu'ici, une fois : il n'est stocké qu'en empreinte.
      def create_api_token
        scopes = Array(params[:scopes]).map(&:to_s) & ApiToken.grantable_scopes_for(user, Current.hub)
        return render_error("no_scope", :unprocessable_content, messages: [ I18n.t("flash.account.api_token_no_scope") ]) if scopes.empty?

        token = user.api_tokens.new(hub: scopes == %w[planto] ? nil : Current.hub, name: params[:name].to_s.strip, scopes: scopes)
        return render_error("invalid", :unprocessable_content, field: "name", messages: token.errors.full_messages) unless token.save

        # Le secret ne doit rester dans aucun cache (navigateur, proxy) : `no-store`.
        no_store
        render json: tokens_json.merge(created: token_json(token), raw_token: token.raw_token), status: :created
      end

      def revoke_api_token
        user.api_tokens.find(params[:id]).revoke!
        render json: tokens_json
      end

      private

      def user = Current.user

      def member = user.member || raise(ActiveRecord::RecordNotFound)

      def member_email = @member_email ||= member.secondary_emails.find(params[:id])

      def refuse_impersonation!
        return if performed? || Current.impersonation.nil?

        render_error("impersonation_refused", :forbidden, messages: [ I18n.t("account.security.impersonation_refused") ])
      end

      def current_password_ok?
        return true if user.authenticate(params[:current_password].to_s)

        user.errors.add(:current_password, :invalid)
        refuse("current_password_invalid", field: "current_password")
        false
      end

      def refuse(code, field:)
        render_error(code, :unprocessable_content, field: field, messages: user.errors.full_messages)
      end

      def emails_json
        u = user.reload
        { email: u.email_address,
          secondary_emails: (u.member&.secondary_emails || []).map { |me| { id: me.id, email: me.email, confirmed: me.confirmed? } } }
      end

      def tokens_json
        grantable = ApiToken.grantable_scopes_for(user, Current.hub)
        { tokens: user.api_tokens.order(created_at: :desc).map { |t| token_json(t) },
          grantable_scopes: grantable, out_of_reach: (ApiToken::SCOPES - %w[network]) - grantable }
      end

      def token_json(token)
        { id: token.id, name: token.name, scopes: Array(token.scopes), revoked: token.revoked_at?,
          last_used: token.last_used_at ? I18n.t("account.api_tokens.last_used", when: I18n.l(token.last_used_at, format: :short)) : I18n.t("account.api_tokens.never_used") }
      end
    end
  end
end
