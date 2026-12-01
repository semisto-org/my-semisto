module Legacy
  # Phase 6.2b — importe l'ancienne app (~/code/terranova) vers la couche membres
  # de Terranova, en étrangleur idempotent. Hérite tous les invariants de
  # Legacy::Importer (idempotence, fusion par email, écriture via le modèle,
  # résolution FK cross-domaine via LegacyRef, rapport de run).
  #
  # Trois cibles, dans cet ordre :
  #   1. legacy `member`          → `Member`            (identité globale, fusion email) ;
  #   2. legacy `lab_membership`  → `MemberEnrollment`  (adhésion membre × hub) ;
  #   3. legacy `member_role`     → rôle de hub (`Membership`) + `InterfaceGrant`
  #                                 via Legacy::MemberRoleMapping.
  #
  # Contrat d'une ligne d'entrée (extraction hors périmètre — synthétique en test) :
  #
  #   { id:, email:, first_name:, last_name:,  # colonnes legacy `members`
  #     status:, joined_at:,                   # (optionnel) statut/date d'adhésion
  #     lab_ids: [legacy lab id, …],           # agrégé depuis `lab_memberships`
  #     roles:   ["admin", "designer", …] }    # agrégé depuis `member_roles`
  #
  # Résolutions cross-domaine (pattern étrangleur) :
  #   • `lab_id`  → Hub via LegacyRef("labs", id)   — lab pas encore importé →
  #                 non résolu (loggé, ISC-227), enrôlement différé sans crash ;
  #   • l'utilisateur porteur des rôles/grants = `member.user` (has_one) ou, à
  #     défaut, l'User de même email. Un membre sans User n'a pas d'accès
  #     Terranova : ses rôles mappés sont différés (compte `roles_deferred`),
  #     jamais posés sur le Member seul.
  #
  # Tallies additionnels (au-delà du Report de base, structurellement figé) exposés
  # sur l'instance : #enrollments_created, #grants_created, #roles_deferred et
  # #unmapped_roles (rôles legacy sans mapping évident — arbitrage Michael).
  class MemberImporter < Importer
    attr_reader :unmapped_roles, :enrollments_created, :grants_created, :roles_deferred, :users_created

    # `default_hub:` (run réel 2026-07-06) — l'ancienne app n'a AUCUNE ligne `labs`/
    # `lab_memberships` en prod : les enrôlements ne peuvent pas dériver des labs.
    # Quand une ligne n'apporte aucun lab résolu, le membre est enrôlé dans ce hub
    # par défaut (Semisto) et ses rôles s'y appliquent. nil = comportement historique.
    def initialize(default_hub: nil)
      super()
      @default_hub = default_hub
      @unmapped_roles = Set.new
      @enrollments_created = 0
      @grants_created = 0
      @roles_deferred = 0
      @users_created = 0
    end

    def legacy_table = "members"
    def target_class = Member

    # Upsert des Member (base — idempotent + fusion email + LegacyRef), puis, par
    # ligne via le hook post-save `after_import_row`, adhésions + rôles. Les hubs
    # visés par les rôles sont résolus via les LegacyRef des labs (importés AVANT
    # cet importeur) : aucune dépendance entre membres, une seule passe suffit.
    def run(rows)
      super
      Rails.logger.info("[Legacy::MemberImporter] #{summary}")
      report
    end

    # Vue agrégée : Report de base + tallies membres (adhésions, grants, différés,
    # rôles non mappés) — pratique pour le log et le récap de PR.
    def summary
      report.to_h.merge(
        users_created: users_created,
        enrollments_created: enrollments_created,
        grants_created: grants_created,
        roles_deferred: roles_deferred,
        unmapped_roles: unmapped_roles.to_a.sort
      )
    end

    private

    # Colonnes `Member` dérivées d'une ligne legacy. `locale` non fourni par le
    # legacy → défaut colonne "fr" (appliqué par le modèle à la création).
    #
    # Le booléen legacy `members.is_admin` (flag d'accès admin Terranova global de
    # l'ancienne app) est INTENTIONNELLEMENT IGNORÉ (obsolète — décision Michael
    # 2026-07-03) : Michael configure les admins lui-même. Il n'est ni lu ici ni
    # propagé vers une Membership/InterfaceGrant.
    def attributes(row)
      { email: row[:email], name: full_name(row) }.compact
    end

    # Fusion par email (ISA 2026-07-02 c). Member#email (normalisé/unique) — pas
    # email_address ; on surcharge donc la colonne du helper de base.
    def match_existing(row)
      merge_by_email(Member.all, row[:email], column: :email)
    end

    def full_name(row)
      [ row[:first_name], row[:last_name] ]
        .filter_map { |part| part.to_s.strip.presence }
        .join(" ")
        .presence
    end

    # --- Hook post-save : adhésions + rôles ----------------------------------

    # Appelé par la base après création/fusion/rejeu de chaque Member : matérialise
    # ses adhésions (MemberEnrollment) et rôles (Membership/InterfaceGrant), tous
    # additifs et idempotents.
    def after_import_row(member, row, _ref)
      ensure_user(member, row)
      hubs = sync_enrollments(member, row)
      apply_roles(member, hubs, row)
    end

    # M1 (plan §3bis) — l'auth legacy vit sur `members.password_digest` (bcrypt,
    # même algorithme que has_secure_password) : le digest est COPIÉ tel quel sur
    # l'User (bypass de `password=`) — Michael se connecte avec son mot de passe
    # actuel. Membre IA ou sans digest → pas d'User créé ici. Si un User de même
    # email existe déjà (prod vivante, provision) : jamais d'écrasement du digest,
    # on ne fait que rattacher le member manquant.
    def ensure_user(member, row)
      return if row[:member_kind].to_s == "ai"
      return if member.user

      if (user = User.find_by(email_address: member.email))
        user.update!(member: member) if user.member_id.nil?
        return
      end
      return if (digest = row[:password_digest].to_s.presence).nil?

      user = User.new(email_address: member.email, full_name: member.name, kind: "human", member: member)
      user.password_digest = digest
      user.created_at = row[:created_at] if row[:created_at].present?
      user.save!
      @users_created += 1
    end

    # lab_membership (member ↔ lab) → MemberEnrollment (member ↔ hub). Idempotent
    # (unicité member × hub). Retourne les hubs effectivement résolus ; aucun lab
    # résolu ET default_hub fourni → enrôlement dans le hub par défaut (run réel :
    # la prod legacy n'a aucun lab).
    def sync_enrollments(member, row)
      hubs = Array(row[:lab_ids]).filter_map do |lab_id|
        hub = resolve!(row, fk_column: "lab_id", legacy_table: "labs", legacy_id: lab_id)
        next unless hub
        enroll!(member, row, hub)
        hub
      end
      if hubs.empty? && @default_hub
        enroll!(member, row, @default_hub)
        hubs = [ @default_hub ]
      end
      hubs
    end

    def enroll!(member, row, hub)
      enrollment = MemberEnrollment.find_or_initialize_by(member: member, hub: hub)
      if enrollment.new_record?
        enrollment.update!(status: enrollment_status(row), joined_on: row[:joined_at])
        @enrollments_created += 1
      end
      ensure_membership(member, hub)
    end

    # Décision PM 2026-07-06 (constaté au run réel : 26/28 users sans Membership →
    # équipe entière sans accès au hub) : tout humain enrôlé AVEC un User reçoit
    # une Membership `member` — dans le legacy, être membre du collectif donnait
    # l'accès. Jamais d'écrasement d'un rôle existant (admin reste admin).
    def ensure_membership(member, hub)
      user = member.user || User.find_by(email_address: member.email)
      return unless user&.kind == "human"
      Membership.find_or_create_by!(user: user, hub: hub) { |m| m.role = "member" }
    end

    def enrollment_status(row)
      status = row[:status].to_s
      MemberEnrollment::STATUSES.include?(status) ? status : "active"
    end

    # member_role → rôle de hub + InterfaceGrants, appliqués à l'User du membre
    # dans chacun de ses hubs. Rôle non mappé → remonté dans unmapped_roles
    # (arbitrage). Rôle mappé mais sans User/hub → différé (roles_deferred).
    def apply_roles(member, hubs, row)
      user = resolve_user(member)
      Array(row[:roles]).map(&:to_s).each do |role|
        mapping = MemberRoleMapping.for(role)
        if mapping.nil?
          @unmapped_roles << role
          next
        end
        if user.nil? || hubs.empty?
          @roles_deferred += 1
          next
        end
        hubs.each do |hub|
          apply_hub_role(user, hub, mapping[:hub_role])
          Array(mapping[:grants]).each { |interface| grant!(user, hub, interface) }
        end
      end
    end

    # Les rôles/grants sont portés par l'User (accès Terranova), jamais le Member
    # seul : has_one :user, sinon même email (clé naturelle, unique des deux côtés).
    def resolve_user(member)
      member.user || User.find_by(email_address: member.email)
    end

    # Élève (ou crée) la Membership du hub. N'écrase jamais un admin existant ;
    # n'élève vers admin que si le rôle mappé l'exige (pas de rétrogradation).
    def apply_hub_role(user, hub, hub_role)
      return if hub_role.blank?
      membership = Membership.find_or_initialize_by(user: user, hub: hub)
      if membership.new_record?
        membership.update!(role: hub_role)
      elsif hub_role == "admin" && membership.role != "admin"
        membership.update!(role: "admin")
      end
    end

    # InterfaceGrant idempotent (unicité user × interface × hub).
    def grant!(user, hub, interface)
      grant = InterfaceGrant.find_or_initialize_by(user: user, interface: interface, hub: hub)
      return unless grant.new_record?
      grant.save!
      @grants_created += 1
    end
  end
end
