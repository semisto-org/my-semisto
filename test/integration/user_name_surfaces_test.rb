require "test_helper"

# #1063 (ISC-966 / ISC-967 / ISC-968 a-b) — OÙ LE PRÉNOM S'AFFICHE, ET OÙ NON.
#
# `display_name` rend le prénom, et il se propage tout seul dans les cent écrans
# qui affichent un nom à côté d'un avatar. Ce banc mesure les deux bords de cette
# décision : l'écran ordinaire qui SUIT (le prénom), et les surfaces qui ne
# suivent PAS — écrans d'identité et sorties de l'application.
#
# Les deux comptes portent un prénom et un nom distincts : un montage où
# « prénom » et « nom complet » se ressembleraient rendrait chaque assertion
# creuse.
class UserNameSurfacesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @moi.update!(first_name: "Michael", last_name: "Brasseur")
    @coequipiere = users(:two)
    @coequipiere.update!(first_name: "Marie-Claire", last_name: "Van den Berg")

    @projet = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                              creator: @moi, access: "all_access")
    [ @moi, @coequipiere ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    sign_in_as @moi
    # `users(:one)` est admin des DEUX hubs fixtures : sans ce geste, la session
    # atterrit sur Semisto Catalunya et tous les écrans de ce banc rendent 404.
    post switch_hub_path(@hub)
  end

  # ── ISC-967 — l'interface suit, sans qu'on touche les écrans un par un ─────

  test "un écran ordinaire nomme les gens par leur PRÉNOM" do
    get project_path(@projet)
    assert_response :success
    doc = Nokogiri::HTML(response.body)

    # `shared/_avatar` est LE point de propagation : son `title` est le nom que
    # tout écran porteur d'avatars affiche au survol. Il suit `display_name`
    # sans qu'aucun de ces écrans ait été touché.
    titres = doc.css("[title]").map { |n| n["title"] }
    assert_includes titres, "Marie-Claire", "le prénom est le défaut de l'interface"
    assert_not_includes titres, "Marie-Claire Van den Berg",
                        "le nom complet est réservé aux trois exceptions"

    # Et le nom rendu EN TEXTE dans le shell (menu du compte) suit la même règle.
    assert_includes doc.text, "Michael"
    assert_not_includes doc.text, "Michael Brasseur"
  end

  test "la pastille d'avatar garde DEUX initiales, tirées du nom complet" do
    get project_people_path(@projet)
    assert_response :success
    doc = Nokogiri::HTML(response.body)

    pastilles = doc.css("[data-testid=project-members] span").map { |s| s.text.strip }
    assert_includes pastilles, "MV", "les initiales de « Marie-Claire Van den Berg », pas « MA »"
    assert_includes pastilles, "MB", "les initiales de « Michael Brasseur », pas « MI »"
  end

  test "une @mention propose le PRÉNOM" do
    get mentions_path(format: :json), params: { q: "marie" }
    assert_response :success
    personne = JSON.parse(response.body).find { |i| i["type"] == "person" }
    assert_equal "Marie-Claire", personne["name"]
  end

  # ── ISC-968 (a) — les trois écrans d'identité ─────────────────────────────

  test "« Mon compte » présente Prénom et Nom, avec les bons autocomplete" do
    get account_path
    assert_response :success
    doc = Nokogiri::HTML(response.body)

    prenom = doc.at_css("[data-testid=account-first-name]")
    nom = doc.at_css("[data-testid=account-last-name]")
    assert prenom, "le champ Prénom"
    assert nom, "le champ Nom"
    assert_equal "given-name", prenom["autocomplete"]
    assert_equal "family-name", nom["autocomplete"]
    assert_equal "Michael", prenom["value"]
    assert_equal "Brasseur", nom["value"]

    assert_includes doc.text, "Prénom"
    assert_nil doc.at_css("[data-testid=account-name]"), "le champ unique a disparu"
  end

  test "« Mon compte » enregistre les deux champs" do
    patch account_path, params: { user: { first_name: "Michaël", last_name: "Brasseur-Dupont" } }
    assert_equal [ "Michaël", "Brasseur-Dupont" ], [ @moi.reload.first_name, @moi.last_name ]
    assert_equal "Michaël Brasseur-Dupont", @moi.full_name
  end

  test "Adminland → Personnes affiche le NOM COMPLET" do
    get hub_settings_people_path
    assert_response :success
    assert_includes Nokogiri::HTML(response.body).text, "Marie-Claire Van den Berg"
  end

  test "« Qui participe » affiche le NOM COMPLET" do
    get project_people_path(@projet)
    assert_response :success
    membres = Nokogiri::HTML(response.body).at_css("[data-testid=project-members]").text
    assert_includes membres, "Marie-Claire Van den Berg"
  end

  # ── ISC-966 — l'invitation en masse accepte les deux formes ───────────────

  test "l'invitation accepte Prénom et Nom séparés" do
    assert_difference -> { User.count }, 1 do
      post hub_settings_people_path,
           params: { invitees: [ { first_name: "Anne", last_name: "Lemercier", email_address: "anne-1063@terranova.test" } ], role: "member" }
    end
    invitee = User.find_by(email_address: "anne-1063@terranova.test")
    assert_equal [ "Anne", "Lemercier" ], [ invitee.first_name, invitee.last_name ]
  end

  test "une ligne qui ne fournit qu'un nom complet continue de fonctionner" do
    assert_difference -> { User.count }, 1 do
      post hub_settings_people_path,
           params: { invitees: [ { name: "Mohammad Weberling", email_address: "mohammad-1063@terranova.test" } ], role: "member" }
    end
    invitee = User.find_by(email_address: "mohammad-1063@terranova.test")
    assert_equal [ "Mohammad", "Weberling" ], [ invitee.first_name, invitee.last_name ],
                 "le découpage est celui de la reprise — au premier espace"
  end

  test "l'ancienne forme `user[name]` d'un seul invité marche encore" do
    post hub_settings_people_path,
         params: { user: { name: "Louis Berger", email_address: "louis-1063@terranova.test" }, role: "member" }
    invitee = User.find_by(email_address: "louis-1063@terranova.test")
    assert_equal [ "Louis", "Berger" ], [ invitee.first_name, invitee.last_name ]
  end

  test "le formulaire d'invitation présente les deux champs" do
    get hub_settings_people_path
    doc = Nokogiri::HTML(response.body)
    assert doc.at_css("[data-testid=invitee-first-name]"), "le champ Prénom"
    assert doc.at_css("[data-testid=invitee-last-name]"), "le champ Nom"
  end

  # ── ISC-968 (b) — ce qui SORT de l'application ────────────────────────────

  test "un e-mail d'invitation nomme l'invité et l'invitant en entier" do
    courriel = InvitationMailer.invite(@coequipiere, @hub, @moi, "Bienvenue !")

    # Les DEUX parties du multipart, pas seulement celle qu'on regarde : un
    # gabarit texte oublié est un e-mail sortant qui dit « Bonjour Michael ».
    courriel.parts.each do |partie|
      corps = partie.body.decoded
      assert_includes corps, "Marie-Claire Van den Berg", "partie #{partie.content_type}"
      assert_includes corps, "Michael Brasseur", "partie #{partie.content_type}"
    end
  end

  test "un e-mail d'invitation à un projet nomme l'invitant en entier" do
    courriel = ProjectInvitationMailer.invite(@coequipiere, @projet, @moi)
    courriel.parts.each do |partie|
      assert_includes partie.body.decoded, "Michael Brasseur", "partie #{partie.content_type}"
    end
  end

  test "le digest quotidien et le récap hebdo saluent par le nom complet" do
    # Ces deux gabarits ne partent qu'à l'issue d'un calcul de digest non vide ;
    # c'est leur SOURCE qu'on gèle — la ligne que #1063 fait basculer.
    %w[digest_mailer/daily my_tasks_mailer/weekly].each do |gabarit|
      %w[text html].each do |format|
        source = Rails.root.join("app/views/#{gabarit}.#{format}.erb").read
        assert_includes source, "@user.full_name", "#{gabarit}.#{format}.erb"
        assert_not_includes source, "@user.display_name", "#{gabarit}.#{format}.erb"
      end
    end
  end

  test "le portail client My Semisto affiche l'équipe en nom complet" do
    # Le portail est un autre sujet (Member) et une autre session : on lit ici la
    # SOURCE de l'écran, celle que #1063 fait basculer.
    gabarit = Rails.root.join("app/views/my_semisto/designs/show.html.erb").read
    assert_includes gabarit, "user.full_name"
    assert_not_includes gabarit, "user.display_name"
  end
end
