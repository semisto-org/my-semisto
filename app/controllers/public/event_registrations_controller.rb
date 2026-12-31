module Public
  # 2026-11-27 (Michael) — INSCRIPTION PUBLIQUE à un événement (chantier
  # participatif, journée bénévoles). Chemin d'écriture non authentifié, sur le
  # modèle de `Public::RegistrationsController` : jeton non devinable, CSRF via le
  # formulaire, portée limitée à UN formulaire, débit borné et pot de miel contre
  # les robots. Aucune donnée d'autres inscrit·es n'est exposée.
  class EventRegistrationsController < ActionController::Base
    layout "public"
    helper PublicRegistrationsHelper
    helper EventRegistrationsHelper
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_form
    rate_limit to: 20, within: 10.minutes, only: :create,
      with: -> { redirect_to public_event_registration_path(params[:token]), alert: t("public.event_registration.too_many") }

    def show
      return render(:closed, status: :ok) unless @form.open?

      @registration = @form.registrations.new
    end

    def create
      return render(:closed, status: :ok) unless @form.open?
      # Le pot de miel : un champ invisible qu'un humain ne remplit jamais.
      return redirect_to(public_event_registration_thanks_path(@form.token)) if params[:website].present?

      @registration = @form.registrations.new(registration_params)
      @registration.phone = nil unless @form.phone_shown?
      @registration.assign_answers(params[:answers])
      if @registration.save
        EventRegistrationMailer.confirmation(@registration).deliver_later
        redirect_to public_event_registration_thanks_path(@form.token, r: @registration.token)
      else
        flash.now[:alert] = @registration.errors.full_messages.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    def thanks
      @registration = @form.registrations.find_by(token: params[:r]) if params[:r].present?
    end

    # « Ajouter à mon agenda » depuis la page de remerciement.
    def calendar
      send_data IcalFeed.new(name: @recording.title, recordings: [ @recording ]).to_s,
                type: "text/calendar", disposition: "attachment",
                filename: "#{@recording.title.parameterize.presence || 'evenement'}.ics"
    end

    private

    def load_form
      @form = EventRegistrationForm.find_by(token: params[:token].to_s)
      return head(:not_found) unless @form

      @entry = @form.schedule_entry
      @recording = @entry.recording
      head(:not_found) unless @recording&.status == "active"
    end

    def registration_params
      params.require(:event_registration).permit(:first_name, :last_name, :email, :phone)
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
