module MySemisto
  # Écran « Mon Profil » (ISC-278/279) — le membre gère ses infos portail et sa
  # visibilité dans l'annuaire.
  #   show       → formulaire pré-rempli.
  #   update     → soumission classique multipart (bio, email, téléphone, ville +
  #                coordonnées géocodées, compétences, avatar). Redirect + flash au
  #                succès ; re-rendu 422 en cas d'erreur de validation (ex. email
  #                déjà pris — l'email est l'identifiant de login unique).
  #   visibility → toggle « Visible dans l'annuaire » persisté immédiatement (JSON) :
  #                le front bascule de façon optimiste et revient en arrière si !ok.
  #   avatar     → suppression (purge) de la photo de profil.
  class ProfileController < BaseController
    def show
      @member = current_member
    end

    def update
      @member = current_member
      @member.assign_attributes(profile_params)
      @member.expertise = clean_expertise
      @member.geocode_city
      assign_names
      attach_avatar

      if @member.save
        # La carte de l'annuaire place chacun au point de sa COMMUNE : une
        # commune encore inconnue se géocode à part, au rythme de Nominatim.
        CommuneGeocodeJob.set(wait: 2.seconds).perform_later if @member.saved_change_to_city? && CommunePosition.unknown_city?(@member.city)
        # 2026-11-04 — la quête du Welcome Day : se présenter est l'un des pas.
        badge = WelcomeQuest.new(@member).award_if_complete!
        redirect_to my_semisto_profile_path, notice: t(badge&.previously_new_record? ? "missions.quest.badge_won" : "my_semisto.profile.saved")
      else
        flash.now[:alert] = duplicate_email? ? t("my_semisto.profile.email_taken") : @member.errors.full_messages.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    # Persistance immédiate du toggle annuaire (ISC-279). Réponse minimale : le
    # front n'a besoin que du statut HTTP (204 ok / 422 refus) pour confirmer/annuler.
    def visibility
      if current_member.update(visible_in_directory: ActiveModel::Type::Boolean.new.cast(params[:visible_in_directory]))
        head :no_content
      else
        head :unprocessable_entity
      end
    end

    # 2026-10-27 — « Je suis disponible pour un stage ». Seule une personne
    # invitée par un hub (`Member#internship_invited?`) peut l'activer ; la
    # localisation est exigée par le modèle, et le refus le dit.
    def internship
      return head(:forbidden) unless current_member.internship_invited?

      available = ActiveModel::Type::Boolean.new.cast(params[:available]) || false
      if current_member.update(internship_available: available)
        redirect_to my_semisto_profile_path, notice: t(available ? "internships.profile.enabled" : "internships.profile.disabled")
      else
        redirect_to my_semisto_profile_path, alert: current_member.errors.full_messages.to_sentence
      end
    end

    # 2026-11-04 — Food Forest Heroes : « Afficher mon prénom dans Qui a
    # semé ». Décoché, la personne compte dans le total sans être nommée.
    def heroes
      shown = ActiveModel::Type::Boolean.new.cast(params[:shown]) || false
      current_member.update!(hide_from_heroes: !shown)
      redirect_to my_semisto_profile_path, notice: t(shown ? "missions.profile.shown" : "missions.profile.hidden")
    end

    def avatar
      current_member.avatar_image.purge_later if current_member.avatar_image.attached?
      redirect_to my_semisto_profile_path, notice: t("my_semisto.profile.saved")
    end

    private

    def profile_params
      params.require(:member).permit(:bio, :email, :phone, :city, :latitude, :longitude, :linkedin_url)
    end

    # `expertise[]` = liste de tags libres (peut être absente si tous retirés).
    def clean_expertise
      Array(params.dig(:member, :expertise)).map { |t| t.to_s.strip }.reject(&:blank?).uniq
    end

    # 2026-10-28 — prénom et nom, éditables par la personne elle-même. Absents
    # du formulaire (un client qui ne les envoie pas), on n'y touche pas.
    def assign_names
      names = params.fetch(:member, {}).slice(:first_name, :last_name)
      return unless names.key?(:first_name) || names.key?(:last_name)

      @member.assign_names(first_name: names.fetch(:first_name, @member.first_name),
                           last_name: names.fetch(:last_name, @member.last_name))
    end

    def attach_avatar
      file = params.dig(:member, :avatar_image)
      @member.avatar_image.attach(file) if file.present?
    end

    def duplicate_email?
      @member.errors.details[:email]&.any? { |e| e[:error] == :taken }
    end
  end
end
