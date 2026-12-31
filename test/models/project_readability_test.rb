require "test_helper"

# ── #1170 (ISC-1070/1072) — « IL N'Y A PAS DE PROJET SECRET DANS TERRANOVA » ───
#
# Renversement de doctrine, daté du 2026-09-09 : `invite_only` cesse de vouloir
# dire « invisible » et ne gouverne plus que l'ÉCRITURE et l'APPARTENANCE.
#
# Ce banc tient les DEUX moitiés du renversement, et la seconde compte autant que
# la première : ce qui s'ouvre (`readable_in_hub`, `openable_by`) ET ce qui NE
# BOUGE PAS (`accessible_to`, dont `Recording.visible_to` — et donc la recherche,
# La totale, les rapports, l'API de la spine et Projecto — découle tout entier).
class ProjectReadabilityTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)   # admin des DEUX hubs (fixtures)
    @member = users(:two)  # membre simple de Wallonie
    Membership.find_or_create_by!(user: @member, hub: @hub) { |m| m.role = "member" }

    @invite_only = create_project("Academy 2026", access: "invite_only")
    @all_access = create_project("Place du village", access: "all_access")
    @mine = create_project("Pépinière", access: "invite_only")
    @mine.project_memberships.find_or_create_by!(user: @member)

    @trash = create_project("Erreur de saisie", access: "invite_only")
    @trash.update!(status: "trashed", trashed_at: Time.current)
    @archive = create_project("Hortifolies 2025", access: "invite_only")
    @archive.update!(status: "archived")
    @template = create_project("Modèle de jardin", access: "invite_only")
    @template.update!(is_template: true)

    @elsewhere = Project.create!(hub: @other_hub, name: "Horta comestible", kind: "circle",
                                creator: @admin, access: "invite_only")
  end

  # ── Ce qui S'OUVRE ──────────────────────────────────────────────────────────

  test "readable_in_hub rend TOUS les projets vivants du hub, membre ou pas" do
    readable = Project.readable_in_hub(@member, @hub)
    assert_includes readable, @invite_only, "c'est tout le renversement : un invite_only se LIT"
    assert_includes readable, @all_access
    assert_includes readable, @mine
    assert_includes readable, @archive, "archiver range, ça ne cache pas (#807)"
  end

  test "readable_in_hub exclut la corbeille et les gabarits" do
    readable = Project.readable_in_hub(@member, @hub)
    assert_not_includes readable, @trash, "#807 — un projet jeté n'est visible de personne"
    assert_not_includes readable, @template, "un gabarit n'est pas un projet qu'on parcourt"
  end

  test "openable_by est bien l'UNION des deux portes" do
    working = Project.openable_by(@member, @hub).to_a
    expected = (Project.accessible_to(@member, @hub).to_a + Project.readable_in_hub(@member, @hub).to_a).uniq
    assert_equal expected.map(&:id).sort, working.map(&:id).sort
    assert_includes working, @invite_only
  end

  # ── Ce qui NE BOUGE PAS — le test de non-régression le plus important ───────
  #
  # Si ce test rougit un jour, c'est que quelqu'un a élargi `accessible_to` : ne
  # pas « corriger » le test. `Recording.visible_to` s'y adosse, et avec lui la
  # recherche, La totale, les rapports, l'API de la spine, Projecto et les cibles
  # de déplacement. La forme imposée par l'ISA (décision du 2026-09-09) est un
  # SECOND SCOPE À CÔTÉ, jamais dedans.
  test "accessible_to est INCHANGÉ : un invite_only dont on n'est pas membre n'y est pas" do
    accessible = Project.accessible_to(@member, @hub)
    assert_not_includes accessible, @invite_only, "l'ouverture en LECTURE ne touche pas la spine"
    assert_includes accessible, @all_access
    assert_includes accessible, @mine
    assert_not_includes accessible, @trash
  end

  test "Recording.visible_to reste borné à accessible_to" do
    board = @invite_only.install_tool!(kind: "message_board", creator: @admin).root_recording
    message = Recording.compose!(bucket: @invite_only, creator: @admin, parent: board,
                                 recordable: Message.new, title: "Compte rendu du 9 septembre")

    assert_not_includes Recording.visible_to(@member, @hub), message,
                        "la recherche, La totale et les rapports lisent CE scope — il ne s'élargit pas"
    assert_includes Recording.openable_by(@member, @hub), message,
                    "…mais l'élément s'OUVRE quand on clique dessus"
  end

  # ── La garde d'écriture ─────────────────────────────────────────────────────

  test "writable_by? dit oui au membre, à l'all_access et à l'admin du hub" do
    assert @mine.writable_by?(@member), "membre du projet"
    assert @all_access.writable_by?(@member), "ouvert à tout le hub"
    assert @invite_only.writable_by?(@admin), "admin du hub"
  end

  test "writable_by? dit non au lecteur non membre, et à personne" do
    assert_not @invite_only.writable_by?(@member)
    assert @invite_only.read_only_for?(@member)
    assert_not @invite_only.writable_by?(nil)
  end

  test "un projet à la corbeille n'est écrivable par personne, pas même par un admin" do
    assert_not @trash.writable_by?(@admin), "#807 — la corbeille reste fermée à tout le monde"
  end

  # ── L'isolation inter-hubs, absolue ────────────────────────────────────────
  #
  # L'ouverture est PAR HUB. Le test est obligatoire : c'est l'invariant le plus
  # cher de Terranova, et une ouverture en lecture est exactement le genre de
  # changement qui le grignote sans bruit.
  test "aucune fuite inter-hubs : le projet d'un autre hub n'est ni lisible ni ouvrable" do
    assert_not_includes Project.readable_in_hub(@admin, @hub), @elsewhere
    assert_not_includes Project.openable_by(@admin, @hub), @elsewhere
    assert_not_includes Project.readable_in_hub(@member, @other_hub), @invite_only
    assert_empty Project.readable_in_hub(@member, nil).to_a, "sans hub, rien ne s'ouvre"
  end

  private

  def create_project(name, access:)
    Project.create!(hub: @hub, name: name, kind: "circle", creator: @admin, access: access).tap do |project|
      project.project_memberships.find_or_create_by!(user: @admin)
    end
  end
end
