require "application_system_test_case"

# #1021 (ISC-860→863) — LE SCÉNARIO COMPLET, AU NAVIGATEUR.
#
# Lier un vrai groupe de trois personnes à un projet, les voir arriver dans la
# liste des membres, sortir l'une d'elles du groupe, et constater qu'elle a
# disparu du projet — pendant qu'une quatrième, invitée en propre, reste. C'est
# la démonstration que l'appartenance est VIVANTE et que la provenance protège
# les invitations personnelles.
#
# Captures desktop ET mobile 390 px (le format que Michael tient pour la PWA :
# `screenshot_responsive` capturait en 414 ; depuis #1215 il capture en 390 par
# émulation d'appareil, cette parade locale fait donc doublon — à retirer.
class ProjectGroupsParityTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @admin.memberships.where.not(hub_id: @hub.id).delete_all

    @projet = Project.create!(hub: @hub, name: "Forêt-jardin Dupont", kind: "design",
                              access: "invite_only", creator: @admin)
    @projet.project_memberships.create!(user: @admin)

    @groupe = @hub.groups.create!(name: "Cercle Design")
    @trois = [ "Nadia Dehors", "Samir Bois", "Lise Ortie" ].map.with_index { |nom, i|
      user = User.create!(email_address: "groupe#{i}@example.com", full_name: nom, password: "password")
      @hub.memberships.create!(user: user, role: "member")
      @groupe.group_memberships.create!(user: user)
      user
    }
    # La quatrième : invitée EN PROPRE, jamais dans le groupe.
    @invitee = User.create!(email_address: "invitee@example.com", full_name: "Perrine Propre", password: "password")
    @hub.memberships.create!(user: @invitee, role: "member")
    @projet.project_memberships.create!(user: @invitee)

    # Un second groupe, laissé NON LIÉ : la grille doit distinguer les deux.
    @autre_groupe = @hub.groups.create!(name: "Cercle Pépinière")
  end

  # 390 px POUR DE VRAI, par le helper du socle.
  #
  # #1358 — CE BANC MESURAIT LE DÉBORDEMENT JUSTE APRÈS AVOIR POSÉ LE VIEWPORT
  # À LA MAIN : `scrollWidth - clientWidth` lu dans la même phrase que la pose,
  # c'est-à-dire une mesure neuve comparée à une mesure que Blink n'a pas encore
  # rafraîchie (#1347). Le nombre annoncé n'était alors pas une largeur de
  # contenu mais la largeur que le test précédent avait laissée à la fenêtre.
  # `en_mobile` attend l'événement `resize` avant de rendre la main.
  #
  # LA SECONDE POSE — celle qui rouvrait le viewport à la HAUTEUR du document
  # pour que le cliché ne coupe pas la grille des groupes — a disparu avec elle.
  # `capturer_cadre!` est la primitive du socle pour ça : le viewport RESTE à la
  # taille du téléphone (donc la mise en page reste celle d'un téléphone, et la
  # mesure du débordement porte sur le vrai viewport de 844 px de haut), et
  # Chrome compose l'image au-delà du cadre visible.
  def capture_390(name)
    en_mobile do |viewport|
      hauteur = page.evaluate_script(
        "Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)"
      ).to_i
      capturer_cadre!(
        Rails.root.join("tmp", "screenshots", "#{name}-mobile390.png").to_s,
        { "x" => 0, "y" => 0, "width" => viewport, "height" => [ hauteur, 844 ].max }
      )
      deborde = page.evaluate_script("document.documentElement.scrollWidth").to_i - viewport
      assert deborde <= 0, "débordement horizontal de #{deborde} px à 390"
    end
  end

  test "lier un groupe, le voir vivre, et sortir quelqu'un du groupe lui ferme le projet" do
    FileUtils.mkdir_p(Rails.root.join("tmp", "screenshots"))
    sign_in_as @admin
    visit project_people_path(@projet)

    # La grille distingue lié / non lié — et rien n'est encore lié.
    assert_selector "[data-testid='project-group-card'][data-linked='false']", count: 2
    assert_selector "[data-testid='link-group']", count: 2

    # LIER « Cercle Design » : ses trois personnes arrivent.
    carte = find("[data-testid='project-group-card'][data-group-id='#{@groupe.id}']")
    accept_confirm { carte.find("[data-testid='link-group']").click }

    assert_selector "[data-testid='project-group-card'][data-group-id='#{@groupe.id}'][data-linked='true']"
    assert_selector "[data-testid='group-linked-badge']", text: /Dans ce projet/
    assert_selector "[data-testid='group-derived-count']", text: /3 personnes ici par ce groupe/
    @trois.each { |u| assert_text u.display_name }
    assert_text @invitee.display_name

    screenshot_fullpage("projecto-project-groups-linked")
    capture_390("projecto-project-groups-linked")

    # Le retrait individuel ne ment pas : il NOMME le groupe et offre les deux
    # gestes réels (ISC-862).
    within("[data-testid='project-members']") { first("[data-testid='carried-by-groups'] summary").click }
    assert_selector "[data-testid='carried-by-groups'][open]"
    assert_text "Cercle Design"
    assert_selector "[data-testid='remove-from-group']"
    assert_selector "[data-testid='unlink-group-from-member']"
    screenshot_fullpage("projecto-project-groups-removal-truth")
    capture_390("projecto-project-groups-removal-truth")

    # SORTIR une personne du groupe (depuis les Paramètres du hub) lui ferme le
    # projet — et la quatrième, invitée en propre, reste.
    sortante = @trois.first
    visit hub_settings_groups_path
    pastille = find("[data-testid='group-card-#{@groupe.id}'] span", text: sortante.display_name, match: :first)
    accept_confirm { pastille.find("[data-testid='group-remove-member']").click }
    assert_no_selector "[data-testid='group-card-#{@groupe.id}'] span", text: sortante.display_name

    visit project_people_path(@projet)
    assert_no_text sortante.display_name
    assert_text @trois.last.display_name
    assert_text @invitee.display_name
    assert_selector "[data-testid='group-derived-count']", text: /2 personnes ici par ce groupe/
  end
end
