module Api
  module V1
    # v2 : « Mon profil » de l'Espace Membre (`MemberProfileScreen`), les gestes
    # de l'écran My Semisto `MySemisto::ProfileController` sur MA fiche membre :
    #   GET    /my/profile             → la fiche, ses interrupteurs et leurs libellés
    #   PATCH  /my/profile             → prénom, nom, bio, e-mail, téléphone, ville,
    #                                    LinkedIn, compétences, et la photo (`avatar`,
    #                                    le `signed_id` d'un envoi direct)
    #   DELETE /my/profile/avatar      → retour aux initiales
    #   PATCH  /my/profile/visibility  → visible dans l'annuaire, ou non
    #   PATCH  /my/profile/internship  → disponible pour un stage (personne invitée)
    #   PATCH  /my/profile/heroes      → son prénom dans « Qui a semé »
    #
    # Les portes sont celles du portail (`require_member!`) : sans fiche membre,
    # 404 `no_member` ; une fiche qui n'entre pas au portail (ni adhésion, ni
    # jardin, ni invitation au stage), 403 `not_a_member`, sauf en prise
    # d'identité. Comme la v1, la prise d'identité peut corriger le profil (un
    # admin qui aide la personne) ; l'acteur réel reste au journal. Un jeton doit
    # porter `projecto`, comme l'accueil membre ; changer l'e-mail (l'identifiant
    # de connexion) reste réservé à la session de l'écran (403 `screen_only`).
    class MyProfileController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_member

      FIELDS = %i[first_name last_name bio email phone city linkedin_url].freeze

      def show
        render json: { member_profile: screen }
      end

      def update
        given = FIELDS.select { params.key?(_1) }
        return render_invalid_type unless given.all? { params[_1].nil? || params[_1].is_a?(String) }
        attrs = given.index_with { params[_1] }
        expertise = params[:expertise]
        return render_invalid_type unless expertise.nil? || (expertise.is_a?(Array) && expertise.all?(String))
        # L'adresse e-mail est l'identifiant de connexion du portail (le lien
        # magique y part) : la changer est un geste de l'écran seulement, sinon
        # un jeton volé suffirait à prendre le compte. Rien n'est enregistré.
        if attrs.key?(:email) && Member.normalize_value_for(:email, attrs[:email].to_s) != @member.email
          require_screen!
          return if performed?
        end

        blob = avatar_blob
        return if performed?

        names = attrs.slice(:first_name, :last_name)
        @member.assign_attributes(attrs.except(:first_name, :last_name).transform_values { _1.to_s })
        @member.expertise = expertise.map(&:strip).reject(&:blank?).uniq unless expertise.nil?
        @member.geocode_city
        if names.any?
          @member.assign_names(first_name: names.fetch(:first_name, @member.first_name),
                               last_name: names.fetch(:last_name, @member.last_name))
        end
        @member.avatar_image.attach(blob) if blob

        unless @member.save
          return render_error("invalid", :unprocessable_content, message: invalid_message, fields: invalid_fields)
        end
        # La commune de la carte de l'annuaire, comme le formulaire v1.
        MunicipalityGeocodeJob.after_profile_save(@member)

        badge_won = WelcomeQuest.new(@member).award_if_complete!&.previously_new_record? || false
        render json: { member_profile: screen, notice: I18n.t(badge_won ? "missions.quest.badge_won" : "my_semisto.profile.saved"), badge_won: badge_won }
      end

      def remove_avatar
        @member.avatar_image.purge_later if @member.avatar_image.attached?
        render json: { member_profile: MemberProfileScreen.new(@member.reload).as_json, notice: I18n.t("my_semisto.profile.saved") }
      end

      def visibility
        visible = boolean(:visible_in_directory)
        return render_invalid_type if visible.nil?
        return render_error("invalid", :unprocessable_content, message: @member.errors.full_messages.to_sentence) unless @member.update(visible_in_directory: visible)
        render json: { member_profile: screen, notice: I18n.t(visible ? "my_semisto.profile.visibility.visible" : "my_semisto.profile.visibility.hidden") }
      end

      # Seule une personne invitée par un hub peut se rendre disponible ; le
      # modèle exige sa localisation, et le refus le dit.
      def internship
        return render_error("not_invited", :forbidden) unless @member.internship_invited?
        available = boolean(:available)
        return render_invalid_type if available.nil?
        unless @member.update(internship_available: available)
          return render_error("invalid", :unprocessable_content, message: @member.errors.full_messages.to_sentence)
        end
        render json: { member_profile: screen, notice: I18n.t(available ? "internships.profile.enabled" : "internships.profile.disabled") }
      end

      # Décoché, la personne compte dans le total sans être nommée.
      def heroes
        return render_error("not_a_member", :forbidden) unless @member.asbl_member?
        shown = boolean(:shown)
        return render_invalid_type if shown.nil?
        @member.update!(hide_from_heroes: !shown)
        render json: { member_profile: screen, notice: I18n.t(shown ? "missions.profile.shown" : "missions.profile.hidden") }
      end

      private

      def screen = MemberProfileScreen.new(@member).as_json

      def load_member
        return if performed?
        @member = current_member
        return render_error("no_member", :not_found) unless @member
        render_error("not_a_member", :forbidden) unless impersonating? || @member.portal_reachable?
      end

      # true, false, ou nil si la valeur n'est pas un booléen JSON.
      def boolean(key)
        value = params[key]
        [ true, false ].include?(value) ? value : nil
      end

      def render_invalid_type = render_error("invalid", :unprocessable_content)

      # La photo : un envoi direct réservé par MOI pour CE hub, dont les
      # premiers octets disent une image (on ne croit ni le type annoncé ni le nom).
      def avatar_blob
        signed_id = params[:avatar]
        return nil if signed_id.nil?
        return render_invalid_type unless signed_id.is_a?(String)

        blob = ApiDirectUpload.blob_for!(signed_id, **upload_owner, hub: current_hub, purpose: "member_avatar")
        sniffed = Marcel::MimeType.for(StringIO.new(blob.service.download_chunk(blob.key, 0...4096)))
        unless MemberProfileScreen::AVATAR_TYPES.include?(sniffed) && blob.byte_size <= MemberProfileScreen::AVATAR_MAX_BYTES
          message = I18n.t("my_semisto.profile.avatar.invalid")
          return render_error("invalid", :unprocessable_content, message: message, fields: { avatar: [ message ] })
        end
        blob.update!(content_type: sniffed) if blob.content_type != sniffed
        blob
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
      end

      def email_taken? = @member.errors.details[:email]&.any? { _1[:error] == :taken }

      def invalid_message
        email_taken? ? I18n.t("my_semisto.profile.email_taken") : @member.errors.full_messages.to_sentence
      end

      # Les erreurs au champ qui les porte ; celles de la fiche (`base`) restent au message.
      def invalid_fields
        fields = @member.errors.to_hash(true).except(:base, :name).transform_keys(&:to_s)
        fields["email"] = [ I18n.t("my_semisto.profile.email_taken") ] if email_taken?
        fields
      end
    end
  end
end
