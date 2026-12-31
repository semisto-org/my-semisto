module Public
  # 2026-11-27 (Michael) — SE DÉSINSCRIRE d'un événement, depuis le lien de
  # l'e-mail de confirmation ou du rappel. Le jeton de l'inscription suffit :
  # pas de compte. GET montre la question, POST désinscrit (un lien ouvert par
  # un antivirus de messagerie ne désinscrit donc personne).
  class EventUnregistrationsController < ActionController::Base
    layout "public"
    helper PublicRegistrationsHelper
    helper EventRegistrationsHelper
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_registration

    def show; end

    def create
      @registration.cancel!
      render :show
    end

    private

    def load_registration
      @registration = EventRegistration.find_by(token: params[:token].to_s)
      return head(:not_found) unless @registration

      @form = @registration.form
      @entry = @form.schedule_entry
      @recording = @entry.recording
      head(:not_found) unless @recording&.status == "active"
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
