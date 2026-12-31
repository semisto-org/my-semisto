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
    @project = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "circle",
                              access: "invite_only", creator: @admin)
    @project.project_memberships.create!(user: @admin)
    @group = @hub.groups.create!(name: "Cercle Design")
    @group.group_memberships.create!(user: @groupie)
  end

  # --- 1. Lier ---------------------------------------------------------------

  test "lier un groupe crée les appartenances manquantes, marquées dérivées" do
    assert_difference -> { @project.project_memberships.count }, 1 do
      ProjectGroup.link!(project: @project, group: @group)
    end
    pm = @project.project_memberships.find_by(user: @groupie)
    assert_not pm.direct, "une arrivée par groupe est DÉRIVÉE, sinon elle ne repartira jamais"
    assert_includes @project.reload.members, @groupie
  end

  test "lier deux fois ne duplique rien et ne lève pas" do
    ProjectGroup.link!(project: @project, group: @group)
    assert_no_difference -> { ProjectGroup.count } do
      assert_no_difference -> { @project.project_memberships.count } do
        ProjectGroup.link!(project: @project, group: @group)
      end
    end
  end

  test "une membership DÉJÀ directe garde sa provenance quand le groupe l'apporte aussi" do
    @project.project_memberships.create!(user: @groupie) # invitée en propre
    ProjectGroup.link!(project: @project, group: @group)
    assert @project.project_memberships.find_by(user: @groupie).direct,
      "une invitée en propre reste directe — sinon un déliage l'éjecterait"
  end

  test "Nova est ignorée par la mécanique de groupe" do
    nova = User.nova
    @group.group_memberships.create!(user: nova)
    @project.project_memberships.where(user: nova).delete_all
    ProjectGroup.link!(project: @project, group: @group)
    assert_not @project.reload.members.include?(nova)
  end

  # --- 2. Entrer dans le groupe ---------------------------------------------

  test "entrer dans un groupe donne accès à tous les projets liés" do
    other = Project.create!(hub: @hub, name: "Pépinière", kind: "circle",
                            access: "invite_only", creator: @admin)
    other.project_memberships.create!(user: @admin)
    ProjectGroup.link!(project: @project, group: @group)
    ProjectGroup.link!(project: other, group: @group)

    new = User.create!(email_address: "nouvelle@example.com", full_name: "Nouvelle", password: "secret123")
    @hub.memberships.create!(user: new, role: "member")
    @group.group_memberships.create!(user: new)

    assert_includes @project.reload.members, new
    assert_includes other.reload.members, new
    assert_not @project.project_memberships.find_by(user: new).direct
  end

  # --- 3. Sortir du groupe ---------------------------------------------------

  test "sortir d'un groupe retire l'accès aux projets où l'on n'était là que par lui" do
    ProjectGroup.link!(project: @project, group: @group)
    assert_includes @project.reload.members, @groupie

    @group.group_memberships.find_by(user: @groupie).destroy!
    assert_not @project.reload.members.include?(@groupie)
  end

  test "sortir d'un groupe ne touche PAS une personne invitée en propre" do
    @project.project_memberships.create!(user: @groupie)
    ProjectGroup.link!(project: @project, group: @group)

    @group.group_memberships.find_by(user: @groupie).destroy!
    assert_includes @project.reload.members, @groupie, "une invitée en propre garde son accès"
  end

  test "sortir d'UN groupe ne retire rien quand un AUTRE groupe lié porte encore la personne" do
    second = @hub.groups.create!(name: "Cercle Pépinière")
    second.group_memberships.create!(user: @groupie)
    ProjectGroup.link!(project: @project, group: @group)
    ProjectGroup.link!(project: @project, group: second)

    @group.group_memberships.find_by(user: @groupie).destroy!
    assert_includes @project.reload.members, @groupie
  end

  # --- 4. Délier -------------------------------------------------------------

  test "délier retire les dérivées orphelines et laisse les directes" do
    direct = User.create!(email_address: "directe@example.com", full_name: "Directe", password: "secret123")
    @hub.memberships.create!(user: direct, role: "member")
    @group.group_memberships.create!(user: direct)
    ProjectGroup.link!(project: @project, group: @group)
    # …puis on l'invite EN PROPRE : sa provenance devient directe.
    @project.project_memberships.find_by(user: direct).update!(direct: true)

    @project.project_groups.find_by(group: @group).destroy!
    @project.reload
    assert_not @project.members.include?(@groupie), "la dérivée orpheline part"
    assert_includes @project.members, direct, "la directe reste"
  end

  test "délier ne retire pas ceux qu'un autre groupe lié porte encore" do
    second = @hub.groups.create!(name: "Cercle Pépinière")
    second.group_memberships.create!(user: @groupie)
    ProjectGroup.link!(project: @project, group: @group)
    ProjectGroup.link!(project: @project, group: second)

    @project.project_groups.find_by(group: @group).destroy!
    assert_includes @project.reload.members, @groupie
  end

  test "délier est refusé s'il laisse le projet sans aucun membre humain" do
    @project.project_memberships.where(user: @admin).destroy_all
    ProjectGroup.link!(project: @project, group: @group)
    link = @project.project_groups.find_by(group: @group)

    assert_no_difference -> { ProjectGroup.count } do
      assert_not link.destroy
    end
    assert_match(/sans aucun membre/, link.errors.full_messages.to_sentence)
    assert_includes @project.reload.members, @groupie
  end

  # --- Isolation & garde du retrait individuel ------------------------------

  test "un groupe d'un AUTRE hub ne se lie pas à ce projet" do
    foreign = hubs(:catalunya).groups.create!(name: "Cercle Barcelone")
    link = ProjectGroup.new(project: @project, group: foreign)
    assert_not link.valid?
    assert_includes link.errors.attribute_names, :group
  end

  test "une personne portée par un groupe lié ne se retire pas individuellement" do
    ProjectGroup.link!(project: @project, group: @group)
    pm = @project.project_memberships.find_by(user: @groupie)

    assert_not pm.destroy, "tant que le groupe est lié, l'accès existe PAR LUI"
    assert_match(/Cercle Design/, pm.errors.full_messages.to_sentence)
    assert_includes @project.reload.members, @groupie
  end

  test "la même règle vaut pour une membership DIRECTE portée par un groupe lié" do
    @project.project_memberships.create!(user: @groupie)
    ProjectGroup.link!(project: @project, group: @group)

    assert_not @project.project_memberships.find_by(user: @groupie).destroy
  end

  test "supprimer le projet emporte ses liaisons et ses appartenances (cascade non bloquée)" do
    ProjectGroup.link!(project: @project, group: @group)
    assert_difference -> { ProjectGroup.count }, -1 do
      @project.destroy!
    end
    assert_not ProjectMembership.exists?(project_id: @project.id)
  end

  test "supprimer le groupe referme les projets qu'il portait" do
    ProjectGroup.link!(project: @project, group: @group)
    @group.destroy!
    assert_not @project.reload.members.include?(@groupie)
  end

  # --- Le garde du dernier humain vaut AUSSI pour la sortie de groupe -------
  #
  # « Un projet ne reste jamais sans membre humain » ne peut pas dépendre de la
  # porte empruntée. Ces cinq cas bornent le refus : il tombe quand le projet se
  # viderait, et JAMAIS quand quelque chose retient encore la personne.

  test "sortir du groupe est REFUSÉ quand la personne est le dernier humain d'un projet lié" do
    ProjectGroup.link!(project: @project, group: @group)
    @project.project_memberships.where(user: @admin).destroy_all
    link = @group.group_memberships.find_by(user: @groupie)

    assert_not link.destroy, "le projet se retrouverait sans personne"
    assert_match(/dernière personne de Forêt-jardin/, link.errors.full_messages.to_sentence)
    assert_includes @project.reload.members, @groupie
  end

  test "…et le refus tient HORS de tout contrôleur (import, console)" do
    ProjectGroup.link!(project: @project, group: @group)
    @project.project_memberships.where(user: @admin).destroy_all

    assert_raises(ActiveRecord::RecordNotDestroyed) do
      GroupMembership.find_by(group: @group, user: @groupie).destroy!
    end
    assert_equal 1, GroupMembership.where(group: @group, user: @groupie).count
  end

  test "sortir du groupe est AUTORISÉ quand un autre humain reste sur le projet" do
    ProjectGroup.link!(project: @project, group: @group) # @admin est toujours membre

    assert @group.group_memberships.find_by(user: @groupie).destroy
    assert_not @project.reload.members.include?(@groupie)
  end

  test "sortir du groupe est AUTORISÉ quand la personne est DIRECTE — elle ne part pas" do
    @project.project_memberships.create!(user: @groupie) # invitée en propre
    ProjectGroup.link!(project: @project, group: @group)
    @project.project_memberships.where(user: @admin).destroy_all

    assert @group.group_memberships.find_by(user: @groupie).destroy,
      "sa sortie du groupe ne la retire pas du projet : rien ne se vide, rien à refuser"
    assert_includes @project.reload.members, @groupie
  end

  test "sortir d'UN groupe est AUTORISÉ quand un AUTRE groupe lié porte encore la personne" do
    second = @hub.groups.create!(name: "Cercle Pépinière")
    second.group_memberships.create!(user: @groupie)
    ProjectGroup.link!(project: @project, group: @group)
    ProjectGroup.link!(project: @project, group: second)
    @project.project_memberships.where(user: @admin).destroy_all

    assert @group.group_memberships.find_by(user: @groupie).destroy
    assert_includes @project.reload.members, @groupie
  end

  test "supprimer le groupe entier est refusé s'il est la seule source d'humains" do
    ProjectGroup.link!(project: @project, group: @group)
    @project.project_memberships.where(user: @admin).destroy_all

    assert_not @group.destroy
    assert_match(/seule source de membres de Forêt-jardin/, @group.errors.full_messages.to_sentence)
    assert_includes @project.reload.members, @groupie
  end

  # --- Ce que l'écran a besoin de savoir ------------------------------------

  test "groupes_porteurs nomme les groupes liés qui contiennent la personne" do
    ProjectGroup.link!(project: @project, group: @group)
    assert_equal [ "Cercle Design" ], @project.holder_groups(@groupie).pluck(:name)
    assert_empty @project.holder_groups(@admin).pluck(:name)
  end
end
