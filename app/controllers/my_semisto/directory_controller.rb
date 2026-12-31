module MySemisto
  # Annuaire Semisto (ISC-276/277) — les membres qui ont choisi d'apparaître
  # (opt-in), groupés A→Z, avec vue liste, vue carte Leaflet et fiche modale.
  #
  # ISC-213 — l'OPT-IN EST LE FILTRE : un membre `visible_in_directory: false`
  # n'apparaît dans AUCUNE réponse. Le tri se fait AU NIVEAU REQUÊTE (jamais en
  # vue) et la fiche est résolue via le même scope → un opt-out renvoie 404
  # (jamais visible, même par URL directe).
  class DirectoryController < BaseController
    before_action :require_asbl_member!
    def show
      return if redirects_to_react

      @members     = directory_scope.to_a
      @city_count  = helpers.my_semisto_municipalities_count(@members)
      # Les positions de la carte sont celles des communes (géocodées sur leur
      # seul nom), la sienne comprise ; sans commune connue, pas d'épingle.
      @positions   = MemberDirectory.municipality_positions
      @geolocated  = @members.select { |m| @positions.key?(m.id) }
      @directory_invite = !impersonating? && current_member.directory_invite?
    end

    # Fiche membre en modal (Turbo Frame `ms-directory-modal`). 404 si le membre
    # n'est pas dans l'annuaire (opt-out ou inexistant).
    def member
      @member = directory_scope.find_by(id: params[:id])
      return head :not_found if @member.nil?
      # Le cadre Turbo de l'annuaire v1 (la fiche en modal) reste un fragment servi ;
      # une navigation pleine page (un lien d'une autre page) ouvre la fiche React.
      return if !turbo_frame_request? && redirects_to_react(id: @member.id)

      # « Activités suivies » — les activités Academy auxquelles CE membre a
      # RÉELLEMENT participé (inscriptions seules, tous hubs). Retour Michael
      # 2026-07-11 : PAS l'union des accès (`all`) — un coordinateur/formateur
      # non inscrit n'a pas « suivi » l'activité. L'union complète reste la règle
      # d'accès du portail Academy (ISC-267), pas de l'annuaire.
      @activities = MySemisto::AccessibleActivities.for(@member).participations
      # Semos (ISC-1609, P34) — payer ce membre depuis sa fiche, si les deux ont
      # un portefeuille ouvert dans le même hub.
      @can_send_semos = Semos::Transfer.recipient?(current_member, @member)
    end

    # 2026-10-28 — « M'ajouter à l'annuaire » (invitation de l'accueil et de
    # l'annuaire). Même effet que l'interrupteur de Mon Profil ; on y atterrit
    # ensuite pour compléter sa fiche (photo, ville, compétences).
    def join
      current_member.update!(visible_in_directory: true)
      redirect_to my_semisto_profile_path, notice: t("my_semisto.directory.invite.joined")
    end

    # « Plus tard » — l'invitation se tait un mois (`Member::DIRECTORY_INVITE_SNOOZE`).
    def snooze
      current_member.update!(directory_invite_snoozed_at: Time.current)
      redirect_back_or_to my_semisto_dashboard_path, notice: t("my_semisto.directory.invite.snoozed")
    end

    private

    # Le scope canonique de l'annuaire — SEULE porte d'accès (liste ET fiche).
    def directory_scope
      Member.where(visible_in_directory: true)
            .where.not(email: [ nil, "" ])
            .order(:name)
    end
  end
end
