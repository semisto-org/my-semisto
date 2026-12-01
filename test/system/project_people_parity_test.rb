require "application_system_test_case"

# Vérification de PARITÉ — « Qui participe à ce projet ? » (#52), écran Basecamp 5
# « Who's on this project? » (articles 1073/1176). Ce test PROUVE l'état réel de
# l'écran au navigateur (desktop + mobile) et capture un screenshot par état pour
# la PR. Parité = fonction & structure, JAMAIS la langue : les libellés sont rendus
# en FR d'après le design (« Qui participe à ce projet ? », « Passer en accès
# total », « Se retirer »…), jamais l'anglais Basecamp verbatim.
class ProjectPeopleParityTest < ApplicationSystemTestCase
  setup do
    @admin  = users(:one) # admin du hub
    @member = users(:two) # membre simple
    @hub = hubs(:wallonie)
    # Le hub courant se résout à la première membership (pas de session hub en
    # test système). On garantit Wallonie pour les DEUX personnes en retirant les
    # autres memberships de l'admin (delete_all : hors callbacks, rollback en fin).
    @admin.memberships.where.not(hub_id: @hub.id).delete_all

    @project = Project.create!(hub: @hub, name: "Forêt-jardin Dupont", kind: "design",
                               access: "invite_only", creator: @admin)
    @project.project_memberships.create!(user: @admin)
    @project.project_memberships.create!(user: @member)

    # Un groupe du hub avec une personne pas encore sur le projet. Depuis #1021,
    # c'est la GRILLE DES GROUPES qui porte le geste (« Ajouter au projet »), et
    # non plus un dépliant qui ajoutait les gens un par un sans mémoire.
    outsider = User.create!(email_address: "outsider@example.com", full_name: "Nadia Dehors", password: "password")
    @hub.memberships.create!(user: outsider, role: "member")
    group = @hub.groups.create!(name: "Cercle Design")
    group.users << outsider
  end

  test "l'écran « Qui participe à ce projet ? » — vue admin (desktop + mobile)" do
    sign_in_as @admin
    visit project_people_path(@project)

    # Grand titre d'après le design (source FR canonique).
    assert_selector "h1", text: "Qui participe à ce projet ?"
    # #744 — la phrase DÉCLARATIVE du mode (le relevé Basecamp du 2026-08-19),
    # et la bascule en lien inline dedans. Le vocabulaire a changé avec elle :
    # « en accès sur invitation » → « sur invitation », « Passer en accès
    # total » → « Passer en accès à tout le hub ».
    assert_selector "[data-testid='access-banner']", text: /Ce projet est sur invitation/i
    assert_selector "[data-testid='access-sentence']", text: /Seules les personnes ci-dessous y ont accès/i
    assert_selector "[data-testid='toggle-access']", text: /Passer en accès à tout le hub/i
    # Liste des membres : propriétaire couronné, badge de rôle.
    assert_selector "[data-testid='project-members']"
    assert_selector "[data-testid='project-owner-crown']"
    assert_text "Propriétaire"
    # Boîte d'invitation : UN SEUL sélecteur de personnes (#780). Le secours sans
    # JS est bien là, mais masqué dès que le combobox vit. #1021 — le dépliant
    # « Ou choisir dans un groupe » a quitté cette boîte : le geste de groupe vit
    # dans la grille, et il porte une mémoire.
    assert_selector "[data-testid='invite-people']"
    assert_selector "[data-testid='invite-people-input']"
    assert_no_selector "[data-testid='invite-fallback-people']", visible: true
    assert_no_selector "[data-testid='invite-from-group']"
    assert_selector "[data-testid='project-groups']"
    assert_selector "[data-testid='link-group']", text: /Ajouter au projet/

    screenshot_fullpage("projecto-who-is-on-project-admin")
  end

  test "l'écran vu par un membre simple : pas de contrôles d'admin, notifications gérables" do
    sign_in_as @member
    visit project_people_path(@project)

    assert_selector "h1", text: "Qui participe à ce projet ?"
    assert_selector "[data-testid='access-banner']"
    # Pas de bascule d'accès ni de boîte d'invitation pour un membre simple.
    assert_no_selector "[data-testid='toggle-access']"
    assert_no_selector "[data-testid='invite-people']"
    # Il gère SES notifications et peut se retirer.
    assert_selector "[data-testid='toggle-notifications']", text: /Notifications activées/
    assert_selector "[data-testid='leave-project']", text: /Se retirer/

    screenshot_fullpage("projecto-who-is-on-project-member")
  end
end
