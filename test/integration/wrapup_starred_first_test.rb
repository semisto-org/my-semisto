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
    creer_projet("Ateliers", "Programme d'automne")
    creer_projet("Cercle IT", "Migration du serveur")
    creer_projet("Zonage du verger", "Rotation 2027", starred: true)

    get activity_feed_path
    assert_response :success

    pilules = css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip }
    assert_equal [ "Zonage du verger", "Ateliers", "Cercle IT" ], pilules,
      "l'étoile passe devant l'alphabet, le reste garde l'ordre des noms"
  end

  test "sans étoile, le Résumé garde l'ordre alphabétique" do
    creer_projet("Zonage du verger", "Rotation 2027")
    creer_projet("Ateliers", "Programme d'automne")

    get activity_feed_path
    pilules = css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip }
    assert_equal [ "Ateliers", "Zonage du verger" ], pilules
  end

  # ── #1030 — L'ÉTOILE EST CELLE DE QUI REGARDE ───────────────────────────────
  # `ProjectMembership.starred` est une propriété de l'APPARTENANCE, jamais du
  # projet. Deux personnes qui étoilent différemment doivent donc lire deux
  # ordres différents — c'est la seule preuve qui distingue « l'étoile de la
  # personne » d'« un projet marqué important pour tout le monde ».
  test "deux personnes, deux étoilages, deux ordres" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }

    ateliers = creer_projet("Ateliers", "Programme d'automne")
    zonage = creer_projet("Zonage du verger", "Rotation 2027")
    # Chacun son étoile, sur un projet que les deux voient.
    [ ateliers, zonage ].each { |p| p.project_memberships.find_or_create_by!(user: autre) }
    zonage.project_memberships.find_by(user: @user).update!(starred: true)
    ateliers.project_memberships.find_by(user: autre).update!(starred: true)

    get activity_feed_path
    assert_equal [ "Zonage du verger", "Ateliers" ],
      css_select("[data-testid=wrapup-project-pill]").map { |n| n.text.strip }
    assert_select "[data-testid=wrapup-project-pill] [data-testid=wrapup-project-star]", 1,
      "une seule pastille porte l'étoile : celle que CETTE personne a étoilée"

    # La même page, l'autre personne : l'ordre s'inverse, et l'étoile change de
    # pastille. Rien n'a bougé côté projet.
    delete session_path
    sign_in_as autre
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
    avec = creer_projet("Cursus 2026-2027", "Inscriptions ouvertes")
    avec.update!(pole: pole)
    creer_projet("Ateliers", "Programme d'automne")

    get activity_feed_path
    assert_response :success

    colore = css_select("[data-testid=wrapup-project-pill][data-pole=academy]").first
    assert colore, "le projet du pôle Academy porte sa pastille colorée"
    assert_includes colore["class"], "tn-project-pill--pole"
    assert_includes colore["style"].to_s, DashboardHelper::POLE_HEX["academy"].delete_prefix("#").scan(/../).map { |c| c.to_i(16) }.join(","),
      "le fond doux est bien celui du pôle"

    neutre = css_select("[data-testid=wrapup-project-pill][data-pole=none]").first
    assert neutre, "un projet sans pôle garde la pastille neutre"
    assert_not_includes neutre["class"], "tn-project-pill--pole"
    assert_nil neutre["style"], "aucune couleur inventée pour un projet sans pôle"
  end

  private

  def creer_projet(nom, titre, starred: false)
    projet = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user)
    projet.project_memberships.find_or_create_by!(user: @user) { |m| m.starred = starred }
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: projet, creator: @user, parent: board, recordable: Message.new, title: titre)
             .record_event!(actor: @user, action: "created")
    projet
  end
end
