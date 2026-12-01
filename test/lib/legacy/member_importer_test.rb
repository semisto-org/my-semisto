require "test_helper"

# Phase 6.2b — Legacy::MemberImporter + Legacy::MemberRoleMapping.
# Données legacy synthétiques inline (pas de fixtures dédiées) : chaque test
# construit ses lignes `member` et pré-câble les LegacyRef des domaines déjà
# importés (labs → Hub), exactement comme le fera l'extraction réelle.
class LegacyMemberImporterTest < ActiveSupport::TestCase
  # Un lab legacy est censé avoir été importé en Hub (LabImporter, hors périmètre) :
  # on simule sa présence via le LegacyRef que tout importeur de domaine consomme.
  def map_lab(legacy_id, hub) = LegacyRef.link!("labs", legacy_id, hub)

  # Ligne legacy `members` synthétique (email unique, hors fixtures one/two).
  def member_row(overrides = {})
    { id: 1, email: "arbre@example.com", first_name: "Arbre", last_name: "Noble" }.merge(overrides)
  end

  # Un User humain (→ provisionne son Member par email via ISC-208). C'est lui qui
  # portera rôles de hub et grants une fois le membre fusionné par email.
  def create_user(email, name: "Test User")
    User.create!(email_address: email, full_name: name, kind: "human", password: "secret-password-123")
  end

  # --- 1. Member : création / idempotence / fusion par email ----------------

  test "importe une ligne member en Member + LegacyRef" do
    report = nil
    assert_difference -> { Member.count } => 1, -> { LegacyRef.count } => 1 do
      report = Legacy::MemberImporter.new.run([ member_row ])
    end
    assert_equal 1, report.created
    member = Member.find_by(email: "arbre@example.com")
    assert_equal "Arbre Noble", member.name
    assert_equal "fr", member.locale # défaut colonne (le legacy ne porte pas la locale)
    assert_equal member, LegacyRef.for("members", 1).new_record
  end

  test "rejeu × 2 = zéro doublon (Member, enrollment, membership, grant, ref)" do
    map_lab(10, hubs(:wallonie))
    create_user("arbre@example.com")
    rows = [ member_row(lab_ids: [ 10 ], roles: %w[admin designer]) ]

    Legacy::MemberImporter.new.run(rows) # 1er passage : crée tout
    assert_no_difference [ -> { Member.count }, -> { MemberEnrollment.count },
                           -> { Membership.count }, -> { InterfaceGrant.count },
                           -> { LegacyRef.count } ] do
      report = Legacy::MemberImporter.new.run(rows)
      assert_equal 0, report.created
    end
  end

  test "fusion par email : un email connu enrichit le Member au lieu de dupliquer" do
    existing = members(:one_member)
    existing.update!(name: nil) # champ vide → enrichissable (la prod vivante ferait foi si rempli)
    rows = [ member_row(id: 5, email: existing.email, first_name: "Un", last_name: "Membre") ]

    assert_no_difference -> { Member.count } do
      Legacy::MemberImporter.new.run(rows)
    end
    assert_equal "Un Membre", existing.reload.name
    assert_equal existing, LegacyRef.for("members", 5).new_record
  end

  test "l'enrichissement n'écrase jamais un champ déjà rempli en prod" do
    existing = members(:one_member)
    existing.update!(name: "Nom d'origine")
    Legacy::MemberImporter.new.run([ member_row(id: 6, email: existing.email, first_name: "Écrasé", last_name: "Non") ])
    assert_equal "Nom d'origine", existing.reload.name
  end

  # --- 2. lab_membership → MemberEnrollment (adhésion par hub) ---------------

  test "lab_membership → MemberEnrollment dans le bon hub, statut et date d'adhésion" do
    map_lab(10, hubs(:wallonie))
    map_lab(20, hubs(:catalunya))
    importer = Legacy::MemberImporter.new

    assert_difference -> { MemberEnrollment.count } => 2 do
      importer.run([ member_row(lab_ids: [ 10, 20 ], status: "active", joined_at: Date.new(2024, 1, 1)) ])
    end
    member = Member.find_by(email: "arbre@example.com")
    assert_equal [ hubs(:catalunya).id, hubs(:wallonie).id ].sort,
                 member.member_enrollments.map(&:hub_id).sort
    assert member.member_enrollments.all? { |e| e.status == "active" && e.joined_on == Date.new(2024, 1, 1) }
    assert_equal 2, importer.enrollments_created
  end

  test "un lab pas encore importé → FK non résolue loggée, enrôlement différé sans crash" do
    importer = Legacy::MemberImporter.new
    assert_difference -> { LegacyUnresolvedRef.count } => 1 do
      assert_no_difference -> { MemberEnrollment.count } do
        importer.run([ member_row(lab_ids: [ 99 ]) ])
      end
    end
    assert_equal 1, importer.report.unresolved
    ref = LegacyUnresolvedRef.last
    assert_equal %w[members 1 lab_id labs 99],
                 [ ref.from_table, ref.from_legacy_id, ref.fk_column, ref.target_table, ref.target_legacy_id ]
  end

  # --- 3. member_role → rôle de hub + InterfaceGrant ------------------------

  test "member_role designer → InterfaceGrant conceptio sur le hub du membre" do
    map_lab(10, hubs(:wallonie))
    user = create_user("designer@example.com")
    importer = Legacy::MemberImporter.new

    assert_difference -> { InterfaceGrant.count } => 1 do
      importer.run([ member_row(id: 7, email: "designer@example.com", lab_ids: [ 10 ], roles: %w[designer]) ])
    end
    assert user.granted?("conceptio", hub: hubs(:wallonie))
    assert_not user.granted?("conceptio", hub: hubs(:catalunya)) # grant hub-scopé, pas de fuite
    assert_equal 1, importer.grants_created
  end

  test "member_role admin → rôle de hub admin SEULEMENT, aucun grant automatique" do
    map_lab(10, hubs(:wallonie))
    user = create_user("boss@example.com")

    # Décision Michael 2026-07-03 : un `admin` legacy → rôle de hub admin, mais
    # AUCUN grant d'office (pas d'accès administratio/finances ; Michael les pose).
    assert_difference -> { Membership.count } => 1 do
      assert_no_difference -> { InterfaceGrant.count } do
        Legacy::MemberImporter.new.run([ member_row(id: 8, email: "boss@example.com", lab_ids: [ 10 ], roles: %w[admin]) ])
      end
    end
    assert_equal "admin", Membership.find_by(user: user, hub: hubs(:wallonie)).role
    assert_not user.granted?("administratio", hub: hubs(:wallonie))
  end

  test "un rôle mappé s'applique à CHACUN des hubs où le membre est enrôlé" do
    map_lab(10, hubs(:wallonie))
    map_lab(20, hubs(:catalunya))
    user = create_user("multi@example.com")
    Legacy::MemberImporter.new.run([ member_row(id: 12, email: "multi@example.com", lab_ids: [ 10, 20 ], roles: %w[designer]) ])

    assert user.granted?("conceptio", hub: hubs(:wallonie))
    assert user.granted?("conceptio", hub: hubs(:catalunya))
  end

  # --- 4. Rôles non mappés (arbitrage) / différés (pas d'accès) --------------

  test "les rôles legacy sans mapping évident sont remontés, jamais devinés" do
    map_lab(10, hubs(:wallonie))
    create_user("poly@example.com")
    importer = Legacy::MemberImporter.new

    assert_difference -> { InterfaceGrant.count } => 1 do # seul `designer` est posé
      importer.run([ member_row(id: 9, email: "poly@example.com", lab_ids: [ 10 ],
                                roles: %w[designer comptable coordination shaper]) ])
    end
    assert_equal %w[comptable coordination shaper], importer.unmapped_roles.to_a.sort
    assert_equal 1, importer.grants_created
  end

  test "un rôle mappé sans utilisateur est différé, jamais posé sur le Member seul" do
    map_lab(10, hubs(:wallonie))
    importer = Legacy::MemberImporter.new

    assert_difference -> { MemberEnrollment.count } => 1 do # l'adhésion ne dépend pas d'un User
      assert_no_difference [ -> { InterfaceGrant.count }, -> { Membership.count } ] do
        importer.run([ member_row(id: 11, email: "sansuser@example.com", lab_ids: [ 10 ], roles: %w[admin designer]) ])
      end
    end
    assert_equal 2, importer.roles_deferred
  end

  # --- 5. Table de mapping (contrat) ----------------------------------------

  test "la table de mapping ne couvre que les rôles évidents" do
    assert_equal({ hub_role: "admin", grants: [] }, Legacy::MemberRoleMapping.for("admin")) # décision Michael 2026-07-03 : pas de grant d'office
    assert_equal %w[conceptio], Legacy::MemberRoleMapping.for("designer")[:grants]
    assert_equal %w[academio], Legacy::MemberRoleMapping.for("formateur")[:grants]
    assert_nil Legacy::MemberRoleMapping.for("comptable")
    assert_equal %w[IT autre communication comptable coordination shaper].sort,
                 Legacy::MemberRoleMapping.unmapped_known_roles.sort
  end

  # --- 6. Users depuis members (plan §3bis M1) + default_hub (run réel) ------

  test "un membre humain avec digest bcrypt obtient un User au digest copié tel quel" do
    digest = BCrypt::Password.create("mon-vieux-mdp").to_s
    row = member_row(member_kind: "human", password_digest: digest,
                     created_at: Time.zone.parse("2020-05-01 08:00"))
    importer = Legacy::MemberImporter.new(default_hub: hubs(:wallonie))
    importer.run([ row ])

    user = User.find_by(email_address: "arbre@example.com")
    assert_equal digest, user.password_digest # copié tel quel — le mot de passe legacy fonctionne
    assert user.authenticate("mon-vieux-mdp")
    assert_equal Member.find_by(email: "arbre@example.com"), user.member
    assert_equal Time.zone.parse("2020-05-01 08:00"), user.created_at
    assert_equal 1, importer.users_created
  end

  test "membre IA ou sans digest → aucun User créé" do
    importer = Legacy::MemberImporter.new(default_hub: hubs(:wallonie))
    importer.run([
      member_row(id: 21, email: "ia@example.com", member_kind: "ai", password_digest: "x"),
      member_row(id: 22, email: "sansmdp@example.com", member_kind: "human", password_digest: nil)
    ])
    assert_nil User.find_by(email_address: "ia@example.com")
    assert_nil User.find_by(email_address: "sansmdp@example.com")
    assert_equal 0, importer.users_created
  end

  test "jamais d'écrasement du digest d'un User existant — la prod vivante fait foi" do
    existing = create_user("arbre@example.com", name: "Existant")
    original_digest = existing.password_digest
    row = member_row(member_kind: "human", password_digest: BCrypt::Password.create("autre-mdp").to_s)
    importer = Legacy::MemberImporter.new(default_hub: hubs(:wallonie))
    importer.run([ row ])

    assert_equal original_digest, existing.reload.password_digest
    assert_equal 0, importer.users_created
  end

  test "sans lab legacy, enrôlement dans le hub par défaut et rôles appliqués dessus" do
    digest = BCrypt::Password.create("x-mdp-long").to_s
    row = member_row(member_kind: "human", password_digest: digest,
                     roles: %w[designer], joined_at: Date.new(2021, 3, 1))
    importer = Legacy::MemberImporter.new(default_hub: hubs(:wallonie))
    importer.run([ row ])

    member = Member.find_by(email: "arbre@example.com")
    enrollment = MemberEnrollment.find_by(member: member, hub: hubs(:wallonie))
    assert enrollment
    assert_equal Date.new(2021, 3, 1), enrollment.joined_on
    user = User.find_by(email_address: "arbre@example.com")
    assert InterfaceGrant.exists?(user: user, hub: hubs(:wallonie), interface: "conceptio")
    assert_equal 1, importer.enrollments_created
  end

  test "sans default_hub le comportement historique est inchangé (rôles différés)" do
    importer = Legacy::MemberImporter.new
    assert_no_difference -> { MemberEnrollment.count } do
      importer.run([ member_row(id: 31, email: "nolab@example.com", roles: %w[designer]) ])
    end
    assert_equal 1, importer.roles_deferred
  end
end
