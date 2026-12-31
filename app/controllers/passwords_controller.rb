class PasswordsController < ApplicationController
  allow_unauthenticated_access
  # C10 : les écrans du compte (activation, mot de passe oublié, lien périmé)
  # ont leur coquille à eux, d'après la maquette ActivationCompte : pas de
  # chrome de l'app, une illustration à côté du formulaire sur grand écran.
  layout "sign_in"
  before_action :set_user_by_token, only: %i[ edit update ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_password_path, alert: t("flash.passwords.retry_later") }
  rate_limit to: 5, within: 3.minutes, only: :resend, with: -> { redirect_to new_password_path, alert: t("flash.passwords.retry_later") }

  def new
  end

  def create
    # 2026-10-21 — toute adresse de la personne ; le lien part à celle qu'elle a
    # tapée (c'est la boîte qu'elle a sous la main), jamais à une autre.
    # 2026-12-16 — une seule porte : un membre de l'ASBL sans compte de l'app
    # choisit aussi son mot de passe par ici.
    if user = User.find_by_any_email(params[:email_address]) || Member.signing_in_on_its_own(params[:email_address])
      typed = params[:email_address].to_s.strip.downcase
      PasswordsMailer.reset(user, **(typed == user.email_address ? {} : { to: typed })).deliver_later
    end

    redirect_to new_session_path, notice: t("flash.passwords.reset_sent")
  end

  def edit
  end

  def update
    if params[:password].present? && @user.update(params.permit(:password, :password_confirmation))
      @user.sessions.destroy_all if @user.is_a?(User)
      redirect_to new_session_path(with: "password"), notice: t("flash.passwords.reset_done")
    else
      redirect_to edit_password_path(params[:token]), alert: t("flash.passwords.mismatch")
    end
  end

  # #1187 b — « on m'a envoyé un lien, j'ai cliqué trop tard ».
  #
  # Le geste tient en un bouton : on reconnaît la personne DANS le jeton périmé
  # (cf. User::INVITATION_TOKEN_READABLE_FOR) et on lui reposte un lien neuf.
  # Rien à comprendre, rien à retaper — surtout pas « mot de passe oublié », qui
  # demande d'oublier un mot de passe qu'on n'a jamais eu.
  #
  # POST, et pas un GET : un lien qui envoie un email se fait suivre par les
  # scanners de messagerie, et chaque envoi en déclencherait un autre.
  def resend
    user, = User.resolve_invitation_token(params[:token])
    return redirect_to(new_password_path, alert: t("flash.passwords.invalid_link")) if user.nil?

    PasswordsMailer.reset(user, from_admin: true).deliver_later
    redirect_to new_session_path, notice: t("flash.passwords.invitation_resent",
      email: user.email_address,
      duration: helpers.distance_of_time_in_words(0, User::INVITATION_TOKEN_EXPIRES_IN))
  end

  private
    # #1187 — DEUX jetons mènent ici, et c'est voulu. Celui du reset self-service
    # (15 min, la personne vient de le demander) et celui de l'invitation
    # (10 jours, quelqu'un d'autre a agi pour elle). Même écran, même geste.
    #
    # Le second sait dire POURQUOI il ne marche pas, et chaque raison a sa sortie :
    # périmé → l'écran à un bouton ; déjà utilisé → le compte existe, il n'y a
    # qu'à se connecter ; illisible → là seulement, le formulaire générique.
    def set_user_by_token
      if @user = User.find_by_password_reset_token(params[:token])
        return
      end
      # Le jeton d'un membre sans compte (signé au nom de Member : il n'ouvre
      # jamais un User, et inversement).
      @user = Member.find_by_password_reset_token(params[:token])
      return if @user&.signs_in_on_its_own?

      @user, state = User.resolve_invitation_token(params[:token])
      case state
      when :valid then @activation = true # l'écran accueille au lieu de « modifier »
      when :expired then render :expired
      when :used then redirect_to new_session_path, notice: t("flash.passwords.already_active")
      else redirect_to new_password_path, alert: t("flash.passwords.invalid_link")
      end
    end
end
