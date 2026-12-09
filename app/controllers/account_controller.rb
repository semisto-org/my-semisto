class AccountController < ApplicationController
  include MemberEmailsManagement
  # #26 — Account & Settings. Every action operates on Current.user and nothing
  # else: there is no :id in the path, so a user can ONLY ever read or edit their
  # own account. Hub-scoping is irrelevant here (the User is global, multi-hub).
  before_action :set_user

  # --- Profil (nom, e-mail, fuseau) -------------------------------------------

  # Les six pages (profil, mot de passe, langue, préférences, notifications, jetons
  # API) sont en React (`/app/account/…`) : ces adresses y redirigent. Les envois
  # (PATCH, POST, DELETE) restent ici, et l'échec d'un envoi rend toujours son
  # formulaire v1 (422).
  def show
    redirige_vers_react
  end

  def update
    if @user.update(profile_params)
      redirect_to account_path, notice: t("flash.account.profile_saved")
    else
      @section = :profile
      render :show, status: :unprocessable_entity
    end
  end

  # --- Adresses secondaires (2026-10-21, voir `MemberEmail`) -------------------
  # Sa propre personne seulement : pas d'`:id` de membre dans le chemin.

  def add_email
    return head(:not_found) unless @user.member

    @new_email = add_member_email(@user.member)
    return if performed?

    @section = :profile
    load_timesheet_ratio
    render :show, status: :unprocessable_entity
  end

  def remove_email  = @user.member ? remove_member_email(@user.member) : head(:not_found)
  def resend_email  = @user.member ? resend_member_email(@user.member) : head(:not_found)
  def primary_email = @user.member ? make_member_email_primary(@user.member) : head(:not_found)

  # #76 — remove one's own avatar (back to initials).
  def remove_avatar
    @user.avatar.purge
    redirect_to account_path, notice: t("flash.account.avatar_removed")
  end

  # --- Changer de mot de passe (connecté) -------------------------------------

  def password
    redirige_vers_react
  end

  def update_password
    unless @user.authenticate(params[:current_password].to_s)
      @user.errors.add(:current_password, :invalid)
      return render :password, status: :unprocessable_entity
    end

    if password_params[:password].blank?
      # has_secure_password only enforces presence on :create, so a blank new
      # password would silently no-op. Reject it explicitly.
      @user.errors.add(:password, :blank)
      return render :password, status: :unprocessable_entity
    end

    if @user.update(password_params)
      # The current session is preserved (we don't destroy sessions here, unlike
      # the forgot-password reset which invalidates everything by design).
      redirect_to account_path, notice: t("flash.account.password_changed")
    else
      render :password, status: :unprocessable_entity
    end
  end

  # --- Langue (locale) --------------------------------------------------------

  def language
    redirige_vers_react
  end

  def update_language
    if @user.update(language_params)
      # I18n.locale is resolved per-request by ApplicationController#switch_locale
      # from Current.user.locale, so the next render already uses the new locale.
      redirect_to language_account_path, notice: t("flash.account.language_changed")
    else
      render :language, status: :unprocessable_entity
    end
  end

  # #894 — la teinte de fond personnelle.
  #
  # La garde vit ICI et dans le modèle, pas dans la vue. La palette rendue par la
  # goutte n'est qu'une SUGGESTION du point de vue du serveur : ce chemin est une
  # route comme une autre, et ce projet a déjà appris qu'une règle posée dans une
  # vue est une règle que l'API contourne. Une valeur hors palette est donc
  # refusée par la validation du modèle, et le refus se VOIT (422 + message).
  #
  # `""` remet la teinte à `nil` : c'est le retour au fond par défaut, et c'est
  # le même chemin — un bouton « aucune » plutôt qu'une seconde route à écrire.
  def update_background_tint
    teinte = params[:background_tint].presence

    if @user.update(background_tint: teinte)
      # `:see_other` et pas le 302 par défaut : Turbo REJOUE un 302 reçu après un
      # envoi de formulaire avec la MÊME méthode, donc en PATCH sur l'accueil —
      # la page ne se rafraîchissait pas et le fond ne changeait pas sous les
      # yeux. Constaté au banc navigateur, pas déduit : le banc d'intégration
      # passait déjà (il suit les redirections en GET, lui).
      return redirect_back(fallback_location: root_path, status: :see_other)
    end

    # Le refus RÉPOND, il ne redirige pas en silence.
    #
    # Un `flash[:alert]` aurait été le réflexe — mais le layout principal de
    # l'app ne rend aucun flash (vérifié, pas supposé), et un message qui n'est
    # affiché nulle part est un refus muet, exactement ce que #883 a coûté.
    #
    # 422 avec le motif en clair est aussi la bonne réponse pour le seul
    # appelant qui puisse arriver ici : la goutte ne PEUT pas produire une valeur
    # hors palette, donc quiconque atteint cette branche a forgé sa requête ou
    # appelle depuis un script. Un statut lui dit quelque chose ; une redirection
    # vers l'accueil, non.
    render plain: t("flash.account.background_tint_refused"), status: :unprocessable_entity
  end

  # --- Préférences d'affichage ------------------------------------------------

  def preferences
    redirige_vers_react
  end

  def update_preferences
    if @user.update(preferences_params)
      redirect_to preferences_account_path, notice: t("flash.account.preferences_saved")
    else
      render :preferences, status: :unprocessable_entity
    end
  end

  # --- Absence (« Out of Office », #823) --------------------------------------
  #
  # Sa propre route, comme le résumé quotidien et l'e-mail hebdomadaire : un
  # formulaire ne doit pouvoir toucher que ce qu'il montre. Passer par
  # `update_preferences` obligerait à faire voyager le format d'heure avec les
  # dates d'absence, et un envoi partiel écraserait l'un des deux.
  def update_away
    if params[:clear].present?
      @user.update!(away_from: nil, away_until: nil, away_message: nil)
      return redirect_to preferences_account_path, notice: t("flash.account.away_cleared")
    end

    if @user.update(away_params)
      redirect_to preferences_account_path, notice: t("flash.account.away_saved")
    else
      render :preferences, status: :unprocessable_entity
    end
  end

  # --- Notifications (« Work Can Wait », #108) --------------------------------

  def notifications
    redirige_vers_react
  end

  # La bascule du résumé quotidien, SEULE. Elle ne passe pas par
  # `update_notifications` : cette action recalcule les types sourdinés et les
  # jours travaillés À PARTIR DU FORMULAIRE, si bien qu'un envoi partiel
  # sourdinerait tout et viderait les heures calmes. Un interrupteur ne doit
  # pouvoir toucher que ce qu'il montre.
  def update_daily_digest
    Current.user.update!(daily_digest_enabled: params[:enabled] == "1")
    redirect_back fallback_location: notifications_account_path,
                  notice: t("flash.account.notifications_saved")
  end

  # « Emailing tasks every Monday ». Même raison qu'au-dessus d'avoir sa route :
  # un interrupteur ne doit toucher que ce qu'il montre.
  def update_weekly_tasks_email
    Current.user.update!(weekly_tasks_email_enabled: params[:enabled] == "1")
    # #784 — depuis la POPUP « Mes tâches », la bascule ne doit ni la fermer ni
    # recharger la page de fond : on revient sur le contenu de la popup, que
    # Turbo remet dans sa frame. `redirect_back` y renverrait sur un écran qui
    # ne porte pas cette frame, et la popup se viderait sous les doigts.
    if params[:popup].present?
      etat = { tab: params[:tab].presence, q: params[:q].presence, completed: params[:completed].presence }.compact
      return redirect_to my_tasks_popup_path(etat)
    end

    redirect_back fallback_location: my_tasks_path,
                  notice: t("flash.account.notifications_saved")
  end

  def update_notifications
    @user.assign_attributes(notification_params)
    # "Quoi" — checkboxes say which kinds to KEEP; we persist the inverse (muted).
    # Kinds absent from the form (unchecked) become muted. Boost is handled by its
    # own column via notification_params, so it is not part of this set.
    kept = Array(params.dig(:user, :notify_kinds)).map(&:to_s)
    @user.muted_notification_kinds = User::MUTABLE_NOTIFICATION_KINDS - kept

    # #132 — "Heures calmes" : jours travaillés cochés (0 = dimanche). Absents = non travaillés.
    @user.quiet_hours_days = Array(params.dig(:user, :quiet_hours_days)).map(&:to_i).uniq.sort

    if @user.save
      redirect_to notifications_account_path, notice: t("flash.account.notifications_saved")
    else
      @section = :notifications
      render :notifications, status: :unprocessable_entity
    end
  end

  # --- Jetons API personnels (ISC-371) ----------------------------------------
  #
  # Émettre un jeton n'est pas un acte d'administration : c'est se donner à
  # soi-même, sur une autre surface, les droits qu'on a déjà. D'où cette page ici
  # plutôt que dans les réglages du hub, où `require_admin` la rendait
  # inatteignable au commun des membres — et donc l'API avec elle.

  def api_tokens
    # Un jeton qu'un envoi v1 vient de créer ne se lit qu'ici, une fois (le message
    # du flash porte le secret) : on ne le perd pas dans la redirection. Seule la
    # clé dédiée au secret le dit ; n'importe quel autre flash redirige.
    return redirige_vers_react unless flash[:api_token_secret]

    @section = :api_tokens
    @tokens = Current.user.api_tokens.order(created_at: :desc)
    @grantable_scopes = grantable_scopes
  end

  def create_api_token
    # ISC-372 — un jeton ne donne jamais plus que son porteur : on retient
    # l'intersection avec ses droits RÉELS. Cocher une case pour un scope qu'on
    # n'a pas ne l'accorde pas ; le jeton naît sans lui, et la page le dit.
    asked = Array(params.dig(:api_token, :scopes)).map(&:to_s)
    scopes = asked & grantable_scopes

    if scopes.empty?
      redirect_to api_tokens_account_path, alert: t("flash.account.api_token_no_scope")
      return
    end

    token = Current.user.api_tokens.create!(
      hub: scopes == %w[planto] ? nil : Current.hub,
      name: params.require(:api_token)[:name], scopes: scopes
    )
    # Le secret n'est lisible qu'ici, une fois : il n'est stocké qu'en empreinte.
    redirect_to api_tokens_account_path,
                notice: t("flash.api_tokens.created", token: token.raw_token),
                flash: { api_token_secret: true }
  end

  def revoke_api_token
    Current.user.api_tokens.find(params[:id]).revoke!
    redirect_to api_tokens_account_path, notice: t("flash.api_tokens.revoked")
  end

  private

  # #747 — le ratio facturé/bénévole du profil, sur l'ANNÉE EN COURS. Hors d'un
  # hub, il n'y a pas de périmètre où compter des heures : la section ne se rend
  # simplement pas (le profil reste accessible pour changer son mot de passe).
  def load_timesheet_ratio
    return if current_hub.nil?

    @timesheet_ratio = Reports::TimesheetQuery.new(
      user: Current.user, hub: current_hub,
      from: Date.current.beginning_of_year, to: Date.current, person: Current.user, tracked_only: true
    )
  end

    def set_user
      @user = Current.user
    end

    # Les scopes que CET utilisateur peut réellement exercer ici — la même
    # autorité que celle qui tranche à chaque requête API (`ApiToken.grantable?`),
    # pas une seconde liste qui dériverait. `network` reste hors formulaire :
    # un jeton réseau se pose depuis /network, pas depuis une page de compte.
    def grantable_scopes
      ApiToken.grantable_scopes_for(Current.user, Current.hub)
    end

    def member_emails_return_path = account_path(anchor: "adresses")

    def profile_params
      params.require(:user).permit(:first_name, :last_name, :email_address, :timezone, :avatar, :birthday_day, :birthday_month) # #1063 (ISC-966)
    end

    def password_params
      params.require(:user).permit(:password, :password_confirmation)
    end

    def language_params
      params.require(:user).permit(:locale)
    end

    def preferences_params
      params.require(:user).permit(:time_format)
    end

    def away_params
      params.require(:user).permit(:away_from, :away_until, :away_message)
    end

    def notification_params
      params.require(:user).permit(
        :boost_notifications, :web_push_enabled,
        :quiet_hours_enabled, :quiet_hours_start, :quiet_hours_end,
        :notification_scope, :event_reminders, :deadline_reminders, # #132
        :daily_digest_enabled # « Emailing a daily summary » — le flag existait sans interrupteur
      )
    end
end
