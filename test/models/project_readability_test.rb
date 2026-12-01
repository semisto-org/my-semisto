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
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)   # admin des DEUX hubs (fixtures)
    @membre = users(:two)  # membre simple de Wallonie
    Membership.find_or_create_by!(user: @membre, hub: @hub) { |m| m.role = "member" }

    @invite_only = creer_projet("Academy 2026", access: "invite_only")
    @all_access = creer_projet("Place du village", access: "all_access")
    @mien = creer_projet("Pépinière", access: "invite_only")
    @mien.project_memberships.find_or_create_by!(user: @membre)

    @corbeille = creer_projet("Erreur de saisie", access: "invite_only")
    @corbeille.update!(status: "trashed", trashed_at: Time.current)
    @archive = creer_projet("Hortifolies 2025", access: "invite_only")
    @archive.update!(status: "archived")
    @gabarit = creer_projet("Modèle de jardin", access: "invite_only")
    @gabarit.update!(is_template: true)

    @ailleurs = Project.create!(hub: @autre_hub, name: "Horta comestible", kind: "circle",
                                creator: @admin, access: "invite_only")
  end

  # ── Ce qui S'OUVRE ──────────────────────────────────────────────────────────

  test "readable_in_hub rend TOUS les projets vivants du hub, membre ou pas" do
    lisibles = Project.readable_in_hub(@membre, @hub)
    assert_includes lisibles, @invite_only, "c'est tout le renversement : un invite_only se LIT"
    assert_includes lisibles, @all_access
    assert_includes lisibles, @mien
    assert_includes lisibles, @archive, "archiver range, ça ne cache pas (#807)"
  end

  test "readable_in_hub exclut la corbeille et les gabarits" do
    lisibles = Project.readable_in_hub(@membre, @hub)
    assert_not_includes lisibles, @corbeille, "#807 — un projet jeté n'est visible de personne"
    assert_not_includes lisibles, @gabarit, "un gabarit n'est pas un projet qu'on parcourt"
  end

  test "openable_by est bien l'UNION des deux portes" do
    ouvrables = Project.openable_by(@membre, @hub).to_a
    attendu = (Project.accessible_to(@membre, @hub).to_a + Project.readable_in_hub(@membre, @hub).to_a).uniq
    assert_equal attendu.map(&:id).sort, ouvrables.map(&:id).sort
    assert_includes ouvrables, @invite_only
  end

  # ── Ce qui NE BOUGE PAS — le test de non-régression le plus important ───────
  #
  # Si ce test rougit un jour, c'est que quelqu'un a élargi `accessible_to` : ne
  # pas « corriger » le test. `Recording.visible_to` s'y adosse, et avec lui la
  # recherche, La totale, les rapports, l'API de la spine, Projecto et les cibles
  # de déplacement. La forme imposée par l'ISA (décision du 2026-09-09) est un
  # SECOND SCOPE À CÔTÉ, jamais dedans.
  test "accessible_to est INCHANGÉ : un invite_only dont on n'est pas membre n'y est pas" do
    accessibles = Project.accessible_to(@membre, @hub)
    assert_not_includes accessibles, @invite_only, "l'ouverture en LECTURE ne touche pas la spine"
    assert_includes accessibles, @all_access
    assert_includes accessibles, @mien
    assert_not_includes accessibles, @corbeille
  end

  test "Recording.visible_to reste borné à accessible_to" do
    board = @invite_only.install_tool!(kind: "message_board", creator: @admin).root_recording
    message = Recording.compose!(bucket: @invite_only, creator: @admin, parent: board,
                                 recordable: Message.new, title: "Compte rendu du 9 septembre")

    assert_not_includes Recording.visible_to(@membre, @hub), message,
                        "la recherche, La totale et les rapports lisent CE scope — il ne s'élargit pas"
    assert_includes Recording.openable_by(@membre, @hub), message,
                    "…mais l'élément s'OUVRE quand on clique dessus"
  end

  # ── La garde d'écriture ─────────────────────────────────────────────────────

  test "writable_by? dit oui au membre, à l'all_access et à l'admin du hub" do
    assert @mien.writable_by?(@membre), "membre du projet"
    assert @all_access.writable_by?(@membre), "ouvert à tout le hub"
    assert @invite_only.writable_by?(@admin), "admin du hub"
  end

  test "writable_by? dit non au lecteur non membre, et à personne" do
    assert_not @invite_only.writable_by?(@membre)
    assert @invite_only.read_only_for?(@membre)
    assert_not @invite_only.writable_by?(nil)
  end

  test "un projet à la corbeille n'est écrivable par personne, pas même par un admin" do
    assert_not @corbeille.writable_by?(@admin), "#807 — la corbeille reste fermée à tout le monde"
  end

  # ── L'isolation inter-hubs, absolue ────────────────────────────────────────
  #
  # L'ouverture est PAR HUB. Le test est obligatoire : c'est l'invariant le plus
  # cher de Terranova, et une ouverture en lecture est exactement le genre de
  # changement qui le grignote sans bruit.
  test "aucune fuite inter-hubs : le projet d'un autre hub n'est ni lisible ni ouvrable" do
    assert_not_includes Project.readable_in_hub(@admin, @hub), @ailleurs
    assert_not_includes Project.openable_by(@admin, @hub), @ailleurs
    assert_not_includes Project.readable_in_hub(@membre, @autre_hub), @invite_only
    assert_empty Project.readable_in_hub(@membre, nil).to_a, "sans hub, rien ne s'ouvre"
  end

  private

  def creer_projet(nom, access:)
    Project.create!(hub: @hub, name: nom, kind: "circle", creator: @admin, access: access).tap do |projet|
      projet.project_memberships.find_or_create_by!(user: @admin)
    end
  end
end
