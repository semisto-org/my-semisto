require "test_helper"

# #803 — le Résumé (Wrap-up) de l'écran Activité met les projets ÉTOILÉS en tête,
# comme chez Basecamp. Ils étaient rangés par ordre alphabétique : le projet qu'on
# a explicitement désigné comme important se retrouvait noyé entre « Ateliers » et
# « Zonage », et le résumé ouvrait sur ce que l'alphabet avait choisi.
class WrapupStarredFirstTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le Résumé range les projets étoilés d'abord" do
    create_project("Ateliers", "Programme d'automne")
    create_project("Cercle IT", "Migration du serveur")
    create_project("Zonage du verger", "Rotation 2027", starred: true)

    get activity_feed_path
    assert_response :success

    pills = css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip }
    assert_equal [ "Zonage du verger", "Ateliers", "Cercle IT" ], pills,
      "l'étoile passe devant l'alphabet, le reste garde l'ordre des noms"
  end

  test "sans étoile, le Résumé garde l'ordre alphabétique" do
    create_project("Zonage du verger", "Rotation 2027")
    create_project("Ateliers", "Programme d'automne")

    get activity_feed_path
    pills = css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip }
    assert_equal [ "Ateliers", "Zonage du verger" ], pills
  end

  # ── #1030 — L'ÉTOILE EST CELLE DE QUI REGARDE ───────────────────────────────
  # `ProjectMembership.starred` est une propriété de l'APPARTENANCE, jamais du
  # projet. Deux personnes qui étoilent différemment doivent donc lire deux
  # ordres différents — c'est la seule preuve qui distingue « l'étoile de la
  # personne » d'« un projet marqué important pour tout le monde ».
  test "deux personnes, deux étoilages, deux ordres" do
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }

    workshops = create_project("Ateliers", "Programme d'automne")
    zoning = create_project("Zonage du verger", "Rotation 2027")
    # Chacun son étoile, sur un projet que les deux voient.
    [ workshops, zoning ].each { |p| p.project_memberships.find_or_create_by!(user: other) }
    zoning.project_memberships.find_by(user: @user).update!(starred: true)
    workshops.project_memberships.find_by(user: other).update!(starred: true)

    get activity_feed_path
    assert_equal [ "Zonage du verger", "Ateliers" ],
      css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip }
    assert_select "[data-testid=wrapup-project-pill] [data-testid=wrapup-project-star]", 1,
      "une seule pastille porte l'étoile : celle que CETTE personne a étoilée"

    # La même page, l'autre personne : l'ordre s'inverse, et l'étoile change de
    # pastille. Rien n'a bougé côté projet.
    delete session_path
    sign_in_as other
    post switch_hub_path(@hub)
    get activity_feed_path
    assert_equal [ "Ateliers", "Zonage du verger" ],
      css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip },
      "l'étoile de l'un ne range pas le résumé de l'autre"
  end

  # ── #1030 — LA COULEUR DE LA PASTILLE VIENT DU PÔLE ─────────────────────────
  test "la pastille prend le fond de son pôle, et reste neutre sans pôle" do
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by(canonical_key: "academy")
    with = create_project("Cursus 2026-2027", "Inscriptions ouvertes")
    with.update!(pole: pole)
    create_project("Ateliers", "Programme d'automne")

    get activity_feed_path
    assert_response :success

    coloured = css_select("[data-testid=wrapup-project-pill][data-pole=academy]").first
    assert coloured, "le projet du pôle Academy porte sa pastille colorée"
    assert_includes coloured["class"], "tn-project-pill--pole"
    assert_includes coloured["style"].to_s, DashboardHelper::POLE_HEX["academy"].delete_prefix("#").scan(/../).map { |c| c.to_i(16) }.join(","),
      "le fond doux est bien celui du pôle"

    neutral = css_select("[data-testid=wrapup-project-pill][data-pole=none]").first
    assert neutral, "un projet sans pôle garde la pastille neutre"
    assert_not_includes neutral["class"], "tn-project-pill--pole"
    assert_nil neutral["style"], "aucune couleur inventée pour un projet sans pôle"
  end

  private

  def create_project(name, title, starred: false)
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user)
    project.project_memberships.find_or_create_by!(user: @user) { |m| m.starred = starred }
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: board, recordable: Message.new, title: title)
             .record_event!(actor: @user, action: "created")
    project
  end
end
