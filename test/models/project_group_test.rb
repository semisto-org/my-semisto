require "test_helper"

# #1021 (ISC-860/861) — UN GROUPE S'AJOUTE AU PROJET, ET L'APPARTENANCE RESTE
# VIVANTE.
#
# Les quatre transitions, chacune isolée, plus ce qui les rend sûres : la
# provenance (`direct`), l'idempotence, la double appartenance, l'isolation de
# hub et Nova. Tout est éprouvé AU MODÈLE, sans passer par un contrôleur : c'est
# précisément ce que l'issue demande de prouver — on entre et sort d'un groupe
# par plusieurs portes, et la règle doit tenir dans toutes.
class ProjectGroupTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @groupie = users(:two)
    @projet = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "circle",
                              access: "invite_only", creator: @admin)
    @projet.project_memberships.create!(user: @admin)
    @groupe = @hub.groups.create!(name: "Cercle Design")
    @groupe.group_memberships.create!(user: @groupie)
  end

  # --- 1. Lier ---------------------------------------------------------------

  test "lier un groupe crée les appartenances manquantes, marquées dérivées" do
    assert_difference -> { @projet.project_memberships.count }, 1 do
      ProjectGroup.lier!(project: @projet, group: @groupe)
    end
    pm = @projet.project_memberships.find_by(user: @groupie)
    assert_not pm.direct, "une arrivée par groupe est DÉRIVÉE, sinon elle ne repartira jamais"
    assert_includes @projet.reload.members, @groupie
  end

  test "lier deux fois ne duplique rien et ne lève pas" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    assert_no_difference -> { ProjectGroup.count } do
      assert_no_difference -> { @projet.project_memberships.count } do
        ProjectGroup.lier!(project: @projet, group: @groupe)
      end
    end
  end

  test "une membership DÉJÀ directe garde sa provenance quand le groupe l'apporte aussi" do
    @projet.project_memberships.create!(user: @groupie) # invitée en propre
    ProjectGroup.lier!(project: @projet, group: @groupe)
    assert @projet.project_memberships.find_by(user: @groupie).direct,
      "une invitée en propre reste directe — sinon un déliage l'éjecterait"
  end

  test "Nova est ignorée par la mécanique de groupe" do
    nova = User.nova
    @groupe.group_memberships.create!(user: nova)
    @projet.project_memberships.where(user: nova).delete_all
    ProjectGroup.lier!(project: @projet, group: @groupe)
    assert_not @projet.reload.members.include?(nova)
  end

  # --- 2. Entrer dans le groupe ---------------------------------------------

  test "entrer dans un groupe donne accès à tous les projets liés" do
    autre = Project.create!(hub: @hub, name: "Pépinière", kind: "circle",
                            access: "invite_only", creator: @admin)
    autre.project_memberships.create!(user: @admin)
    ProjectGroup.lier!(project: @projet, group: @groupe)
    ProjectGroup.lier!(project: autre, group: @groupe)

    nouvelle = User.create!(email_address: "nouvelle@example.com", full_name: "Nouvelle", password: "secret123")
    @hub.memberships.create!(user: nouvelle, role: "member")
    @groupe.group_memberships.create!(user: nouvelle)

    assert_includes @projet.reload.members, nouvelle
    assert_includes autre.reload.members, nouvelle
    assert_not @projet.project_memberships.find_by(user: nouvelle).direct
  end

  # --- 3. Sortir du groupe ---------------------------------------------------

  test "sortir d'un groupe retire l'accès aux projets où l'on n'était là que par lui" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    assert_includes @projet.reload.members, @groupie

    @groupe.group_memberships.find_by(user: @groupie).destroy!
    assert_not @projet.reload.members.include?(@groupie)
  end

  test "sortir d'un groupe ne touche PAS une personne invitée en propre" do
    @projet.project_memberships.create!(user: @groupie)
    ProjectGroup.lier!(project: @projet, group: @groupe)

    @groupe.group_memberships.find_by(user: @groupie).destroy!
    assert_includes @projet.reload.members, @groupie, "une invitée en propre garde son accès"
  end

  test "sortir d'UN groupe ne retire rien quand un AUTRE groupe lié porte encore la personne" do
    second = @hub.groups.create!(name: "Cercle Pépinière")
    second.group_memberships.create!(user: @groupie)
    ProjectGroup.lier!(project: @projet, group: @groupe)
    ProjectGroup.lier!(project: @projet, group: second)

    @groupe.group_memberships.find_by(user: @groupie).destroy!
    assert_includes @projet.reload.members, @groupie
  end

  # --- 4. Délier -------------------------------------------------------------

  test "délier retire les dérivées orphelines et laisse les directes" do
    directe = User.create!(email_address: "directe@example.com", full_name: "Directe", password: "secret123")
    @hub.memberships.create!(user: directe, role: "member")
    @groupe.group_memberships.create!(user: directe)
    ProjectGroup.lier!(project: @projet, group: @groupe)
    # …puis on l'invite EN PROPRE : sa provenance devient directe.
    @projet.project_memberships.find_by(user: directe).update!(direct: true)

    @projet.project_groups.find_by(group: @groupe).destroy!
    @projet.reload
    assert_not @projet.members.include?(@groupie), "la dérivée orpheline part"
    assert_includes @projet.members, directe, "la directe reste"
  end

  test "délier ne retire pas ceux qu'un autre groupe lié porte encore" do
    second = @hub.groups.create!(name: "Cercle Pépinière")
    second.group_memberships.create!(user: @groupie)
    ProjectGroup.lier!(project: @projet, group: @groupe)
    ProjectGroup.lier!(project: @projet, group: second)

    @projet.project_groups.find_by(group: @groupe).destroy!
    assert_includes @projet.reload.members, @groupie
  end

  test "délier est refusé s'il laisse le projet sans aucun membre humain" do
    @projet.project_memberships.where(user: @admin).destroy_all
    ProjectGroup.lier!(project: @projet, group: @groupe)
    lien = @projet.project_groups.find_by(group: @groupe)

    assert_no_difference -> { ProjectGroup.count } do
      assert_not lien.destroy
    end
    assert_match(/sans aucun membre/, lien.errors.full_messages.to_sentence)
    assert_includes @projet.reload.members, @groupie
  end

  # --- Isolation & garde du retrait individuel ------------------------------

  test "un groupe d'un AUTRE hub ne se lie pas à ce projet" do
    etranger = hubs(:catalunya).groups.create!(name: "Cercle Barcelone")
    lien = ProjectGroup.new(project: @projet, group: etranger)
    assert_not lien.valid?
    assert_includes lien.errors.attribute_names, :group
  end

  test "une personne portée par un groupe lié ne se retire pas individuellement" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    pm = @projet.project_memberships.find_by(user: @groupie)

    assert_not pm.destroy, "tant que le groupe est lié, l'accès existe PAR LUI"
    assert_match(/Cercle Design/, pm.errors.full_messages.to_sentence)
    assert_includes @projet.reload.members, @groupie
  end

  test "la même règle vaut pour une membership DIRECTE portée par un groupe lié" do
    @projet.project_memberships.create!(user: @groupie)
    ProjectGroup.lier!(project: @projet, group: @groupe)

    assert_not @projet.project_memberships.find_by(user: @groupie).destroy
  end

  test "supprimer le projet emporte ses liaisons et ses appartenances (cascade non bloquée)" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    assert_difference -> { ProjectGroup.count }, -1 do
      @projet.destroy!
    end
    assert_not ProjectMembership.exists?(project_id: @projet.id)
  end

  test "supprimer le groupe referme les projets qu'il portait" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    @groupe.destroy!
    assert_not @projet.reload.members.include?(@groupie)
  end

  # --- Le garde du dernier humain vaut AUSSI pour la sortie de groupe -------
  #
  # « Un projet ne reste jamais sans membre humain » ne peut pas dépendre de la
  # porte empruntée. Ces cinq cas bornent le refus : il tombe quand le projet se
  # viderait, et JAMAIS quand quelque chose retient encore la personne.

  test "sortir du groupe est REFUSÉ quand la personne est le dernier humain d'un projet lié" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    @projet.project_memberships.where(user: @admin).destroy_all
    lien = @groupe.group_memberships.find_by(user: @groupie)

    assert_not lien.destroy, "le projet se retrouverait sans personne"
    assert_match(/dernière personne de Forêt-jardin/, lien.errors.full_messages.to_sentence)
    assert_includes @projet.reload.members, @groupie
  end

  test "…et le refus tient HORS de tout contrôleur (import, console)" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    @projet.project_memberships.where(user: @admin).destroy_all

    assert_raises(ActiveRecord::RecordNotDestroyed) do
      GroupMembership.find_by(group: @groupe, user: @groupie).destroy!
    end
    assert_equal 1, GroupMembership.where(group: @groupe, user: @groupie).count
  end

  test "sortir du groupe est AUTORISÉ quand un autre humain reste sur le projet" do
    ProjectGroup.lier!(project: @projet, group: @groupe) # @admin est toujours membre

    assert @groupe.group_memberships.find_by(user: @groupie).destroy
    assert_not @projet.reload.members.include?(@groupie)
  end

  test "sortir du groupe est AUTORISÉ quand la personne est DIRECTE — elle ne part pas" do
    @projet.project_memberships.create!(user: @groupie) # invitée en propre
    ProjectGroup.lier!(project: @projet, group: @groupe)
    @projet.project_memberships.where(user: @admin).destroy_all

    assert @groupe.group_memberships.find_by(user: @groupie).destroy,
      "sa sortie du groupe ne la retire pas du projet : rien ne se vide, rien à refuser"
    assert_includes @projet.reload.members, @groupie
  end

  test "sortir d'UN groupe est AUTORISÉ quand un AUTRE groupe lié porte encore la personne" do
    second = @hub.groups.create!(name: "Cercle Pépinière")
    second.group_memberships.create!(user: @groupie)
    ProjectGroup.lier!(project: @projet, group: @groupe)
    ProjectGroup.lier!(project: @projet, group: second)
    @projet.project_memberships.where(user: @admin).destroy_all

    assert @groupe.group_memberships.find_by(user: @groupie).destroy
    assert_includes @projet.reload.members, @groupie
  end

  test "supprimer le groupe entier est refusé s'il est la seule source d'humains" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    @projet.project_memberships.where(user: @admin).destroy_all

    assert_not @groupe.destroy
    assert_match(/seule source de membres de Forêt-jardin/, @groupe.errors.full_messages.to_sentence)
    assert_includes @projet.reload.members, @groupie
  end

  # --- Ce que l'écran a besoin de savoir ------------------------------------

  test "groupes_porteurs nomme les groupes liés qui contiennent la personne" do
    ProjectGroup.lier!(project: @projet, group: @groupe)
    assert_equal [ "Cercle Design" ], @projet.groupes_porteurs(@groupie).pluck(:name)
    assert_empty @projet.groupes_porteurs(@admin).pluck(:name)
  end
end
