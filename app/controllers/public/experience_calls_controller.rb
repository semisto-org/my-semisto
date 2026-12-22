module Public
  # Semisto Experience (Michael, 2026-12-22) : L'APPEL À FORMATEUR·RICES : une
  # page publique, un seul lien à diffuser, pour un hub désigné par son slug
  # (comme `/join/:hub`). On y voit le calendrier (dates ouvertes, closes,
  # attribuées, avec leur thème de saison) et l'on demande son LIEN PERSONNEL
  # (`/experience/:token`), qui reste la seule porte pour proposer. Chaque date
  # sans activité retenue montre des idées de thèmes de saison (locale `ideas`).
  #
  # Le lien ne s'affiche JAMAIS sur la page : il part par e-mail à l'adresse
  # saisie. Quelqu'un qui tape l'adresse d'un·e autre ne reçoit donc rien, et
  # la réponse est la même que l'adresse soit connue ou nouvelle. Écriture
  # dédiée sous CSRF, débit borné et pot de miel ; 404 plat pour un hub sans
  # type Semisto Experience.
  class ExperienceCallsController < ActionController::Base
    layout "public"
    helper_method :experience_call_trainer_name
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_hub
    rate_limit to: 5, within: 10.minutes, only: :create,
      with: -> { redirect_to public_experience_call_path(@hub.slug), alert: t("public.experience_call.too_many") }

    def show
      load_calendar
      @request = Request.new
    end

    def create
      # Pot de miel : un robot remplit tout, une personne ne voit pas ce champ.
      return redirect_to(public_experience_call_path(@hub.slug)) if params[:website].present?

      @request = Request.new(request_params)
      unless @request.valid?
        load_calendar
        flash.now[:alert] = @request.errors.full_messages.to_sentence
        return render(:show, status: :unprocessable_entity)
      end

      trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact_for(@request))
      ExperienceMailer.invitation(trainer).deliver_later
      trainer.update!(invitation_sent_at: Time.current)
      redirect_to public_experience_call_thanks_path(@hub.slug), notice: @request.email
    rescue ActiveRecord::RecordInvalid
      load_calendar
      flash.now[:alert] = t("public.experience_call.failed")
      render :show, status: :unprocessable_entity
    end

    def thanks
      @email = flash[:notice]
    end

    # Le formulaire : prénom et e-mail obligatoires, le nom facultatif.
    class Request
      include ActiveModel::Model
      include ActiveModel::Attributes

      attribute :first_name, :string
      attribute :last_name, :string
      attribute :email, :string

      def first_name = super.to_s.strip
      def last_name = super.to_s.strip
      def email = super.to_s.strip.downcase

      validates :first_name, presence: true, length: { maximum: 100 }
      validates :last_name, length: { maximum: 100 }
      validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 200 }

      def self.model_name = ActiveModel::Name.new(self, nil, "ExperienceCallRequest")
      def self.i18n_scope = :activerecord


      def normalized_email = email.to_s
    end

    private

    # « Julien Canon » : la personne qui anime une date prise (Michael,
    # 2026-12-22), en casse civile, jamais son adresse.
    def experience_call_trainer_name(trainer)
      contact = trainer&.contact
      return "" unless contact

      last = contact.last_name.to_s.strip
      last = last.downcase.gsub(/(\A|[\s\-'’])(\p{L})/) { "#{$1}#{$2.upcase}" } if last.present? && last == last.upcase
      [ contact.first_name.to_s.strip.presence, last.presence ].compact.join(" ")
    end

    # Une adresse déjà connue de l'annuaire : on reprend ce contact, sans
    # doublon ni modification (comme l'invitation par l'Academy).
    def contact_for(req)
      @hub.contacts.people.find_by("LOWER(contacts.email) = ?", req.normalized_email) ||
        @hub.contacts.create!(kind: "person", first_name: req.first_name, last_name: req.last_name.to_s, email: req.normalized_email)
    end

    # Le calendrier à venir : tout ce qui n'est pas retiré par la coordination.
    # Une date attribuée montre le titre de l'activité retenue et le nom de qui l'anime.
    def load_calendar
      @slots = @hub.experience_slots.upcoming.chronological.where(status: %w[open assigned])
                   .includes(:training_location, :experience_proposals).to_a
      @rule = ExperienceShareRule.in_force_on(@hub, Date.current)
    end

    def request_params
      params.fetch(:experience_call_request, {}).permit(:first_name, :last_name, :email)
    end

    def load_hub
      @hub = Hub.find_by(slug: params[:hub])
      head(:not_found) unless @hub&.training_types&.where(experience: true)&.exists?
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
