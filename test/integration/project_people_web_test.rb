require "test_helper"

# Issue #52 — People & Team : écran « Personnes » du projet.
#
# Un écran, au niveau projet (fil d'Ariane = projet), qui réunit :
#   - la liste des membres du projet (avatar, nom, pill de rôle, couronne sur
#     le·la propriétaire = creator) ;
#   - un panneau d'invitation : relier un User du hub (existant ou créé/invité)
#     au projet via ProjectMembership, e-mail d'invitation envoyé ;
#   - promotion/rétrogradation (réutilise le rôle HUB admin/membre) ;
#   - retrait (ProjectMembership#destroy, jamais le·la propriétaire) ;
#   - la grille des Groups du hub (ISC-46) : lister + créer.
#
# Règles dures : seul un admin (hub ou projet) invite/gère les rôles ; isolation
# hub stricte (aucune personne d'un autre hub) ; le·la propriétaire (creator) ne
# peut être retiré·e.
class ProjectPeopleWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub     = hubs(:wallonie)
    @admin   = users(:one)  # only admin of Wallonie
    @member  = users(:two)  # plain member of Wallonie
    @project = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "circle",
                               access: "all_access", creator: @admin)
    @project.project_memberships.create!(user: @admin)
    @project.project_memberships.create!(user: @member)
  end

  # --- Rendu de l'écran « Personnes » ----------------------------------------

  test "le projet a un écran Personnes qui liste les membres avec rôle et couronne" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_response :success
    # #52 (parité) — le grand titre est désormais « Qui participe à ce projet ? »
    # (source FR canonique = design). Les data-testid restent le contrat machine.
    assert_select "h1", /Qui participe à ce projet/
    # Les deux membres apparaissent.
    assert_select "body", /#{@admin.display_name}/
    assert_select "body", /#{@member.display_name}/
    # Le·la propriétaire (creator) porte une couronne.
    assert_select "[data-testid=?]", "project-owner-crown"
    # Bouton d'invitation visible pour un admin.
    assert_select "[data-testid=?]", "invite-people"
    # Grille de groupes présente.
    assert_select "[data-testid=?]", "project-groups"
  end

  test "un membre simple voit l'écran sans les contrôles d'admin" do
    sign_in_as @member
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_response :success
    assert_select "[data-testid=?]", "invite-people", false
  end

  # --- #1283 — l'écran DIT pourquoi il n'a pas de geste ------------------------
  #
  # Retour utilisateur : « Je veux changer les membres du projet pas possible NB
  # supprimer Lydie, ajouter julie (bon c'est vrai que je ne suis pas -encore-
  # propriétaire) ». Le refus était CONFORME, mais muet : la page se rendait sans
  # boîte d'invitation, sans bouton « retirer » et sans un mot — si bien que la
  # personne a cherché la cause du côté de la propriété du projet, que la
  # couronne 👑 juste au-dessus rend plausible, alors qu'elle n'y donne rien.

  test "#1283 — un membre simple lit POURQUOI il n'a pas le geste, et à qui demander" do
    sign_in_as @member
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_response :success
    assert_select "[data-testid=?]", "manage-restricted"
    # La règle NOMMÉE : c'est le rôle hub, pas la propriété du projet.
    assert_select "[data-testid=?]", "manage-restricted", /admins du hub/
    assert_select "[data-testid=?]", "manage-restricted", /propriétaire du projet n'y donne pas droit/
    # …et le seul geste qui reste à sa portée : demander à quelqu'un de nommé.
    assert_select "[data-testid=?]", "manage-restricted", /#{Regexp.escape(@admin.full_name)}/
  end

  test "#1283 — être PROPRIÉTAIRE du projet ne suffit pas, et la phrase le dit" do
    projet = Project.create!(hub: @hub, name: "Jardin-forêt de Bioul", kind: "circle",
                             access: "invite_only", creator: @member) # créateur = membre simple
    projet.project_memberships.create!(user: @member)
    projet.project_memberships.create!(user: @admin)

    sign_in_as @member
    post switch_hub_path(@hub)

    get project_people_path(projet)
    assert_response :success
    # La couronne est bien là — et ne donne toujours aucun geste.
    assert_select "[data-testid=?]", "project-owner-crown"
    assert_select "[data-testid=?]", "invite-people", false
    assert_select "[data-testid=?]", "manage-restricted"
  end

  test "#1283 — un admin du hub, qui a les gestes, ne lit pas la phrase" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_response :success
    assert_select "[data-testid=?]", "invite-people"
    assert_select "[data-testid=?]", "manage-restricted", false
  end

  test "#1283 — le refus de retrait NOMME sa règle au lieu de dire seulement non" do
    tiers = User.create!(email_address: "lydie.1283@example.com", password: "password",
                         first_name: "Lydie", last_name: "Martin")
    @hub.memberships.create!(user: tiers, role: "member")
    @project.project_memberships.create!(user: tiers)

    sign_in_as @member
    post switch_hub_path(@hub)

    assert_no_difference -> { @project.project_memberships.count } do
      delete project_project_membership_path(@project, tiers)
    end
    assert_match(/admin du hub/, flash[:alert])
  end

  # --- Invitation -------------------------------------------------------------

  # ISC-614 — les deux tests d'invitation sont gelés HORS période calme :
  # pendant elle, l'email se tait (épinglé par quiet_email_period_test).
  test "un admin invite une personne EXISTANTE du hub sur le projet" do
    travel_to Date.new(2026, 9, 10) do
      # Une 3e personne, membre du hub mais pas du projet.
      newcomer = User.create!(email_address: "newcomer@example.com", full_name: "Nouvelle Recrue", password: "secret123")
      @hub.memberships.create!(user: newcomer, role: "member")
      sign_in_as @admin
      post switch_hub_path(@hub)

      assert_difference -> { @project.project_memberships.where(user: newcomer).count }, 1 do
        assert_emails 1 do
          post project_people_path(@project), params: { email_address: newcomer.email_address, role: "member" }
        end
      end
      assert_response :redirect
    end
  end

  test "un admin invite une personne INCONNUE : crée le User, le relie au hub et au projet" do
    travel_to Date.new(2026, 9, 10) do
      sign_in_as @admin
      post switch_hub_path(@hub)

      assert_difference [ "User.count", "Membership.count", "ProjectMembership.count" ], 1 do
        assert_emails 1 do
          post project_people_path(@project), params: { email_address: "brand-new@example.com", role: "member" }
        end
      end
      invited = User.find_by(email_address: "brand-new@example.com")
      assert @hub.users.exists?(invited.id), "la personne invitée est membre du hub"
      assert @project.members.exists?(invited.id), "la personne invitée est membre du projet"
    end
  end

  test "inviter avec le rôle admin promeut la personne au niveau du hub" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { email_address: "boss@example.com", role: "admin" }
    invited = User.find_by(email_address: "boss@example.com")
    assert @hub.memberships.find_by(user: invited).admin?, "le rôle hub demandé est appliqué"
  end

  test "un membre simple ne peut pas inviter sur le projet" do
    sign_in_as @member
    post switch_hub_path(@hub)

    assert_no_difference -> { @project.project_memberships.count } do
      post project_people_path(@project), params: { email_address: "nope@example.com", role: "member" }
    end
    assert_response :redirect
  end

  # --- Rôles (promotion / rétrogradation, sur la Membership HUB) --------------

  test "un admin promeut un membre du projet en admin du hub" do
    membership = memberships(:two_wallonie) # @member dans Wallonie
    sign_in_as @admin
    post switch_hub_path(@hub)

    patch project_person_role_path(@project, membership), params: { role: "admin" }
    assert membership.reload.admin?
    assert_response :redirect
  end

  test "un admin rétrograde un admin (tant qu'il en reste un)" do
    # Promouvoir d'abord @member pour qu'il y ait deux admins.
    memberships(:two_wallonie).update!(role: "admin")
    membership = memberships(:two_wallonie)
    sign_in_as @admin
    post switch_hub_path(@hub)

    patch project_person_role_path(@project, membership), params: { role: "member" }
    assert_not membership.reload.admin?
  end

  test "un membre simple ne peut pas changer les rôles" do
    membership = memberships(:two_wallonie)
    sign_in_as @member
    post switch_hub_path(@hub)

    patch project_person_role_path(@project, membership), params: { role: "admin" }
    assert_not membership.reload.admin?
    assert_response :redirect
  end

  # --- Retrait ----------------------------------------------------------------

  test "un admin retire une personne du projet" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    assert_difference -> { @project.project_memberships.where(user: @member).count }, -1 do
      delete project_project_membership_path(@project, @member)
    end
  end

  # #814 — LA GARDE A CHANGÉ DE NATURE. Elle protégeait le CRÉATEUR : il ne
  # pouvait jamais quitter un projet, même après l'avoir passé à quelqu'un
  # d'autre, même s'il n'y travaillait plus depuis un an. Ce qu'on protège
  # désormais n'est pas une personne mais le fait qu'un projet ne se retrouve pas
  # SANS PERSONNE. Ce test disait l'ancienne règle ; il dit maintenant la
  # nouvelle, avec ses deux faces.
  test "le·la créateur·rice peut être retiré·e s'il reste quelqu'un d'autre" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    # C0 (#122) : il reste un autre « Admin du projet ».
    @project.project_memberships.find_by(user: @member).update!(role: "admin")
    assert_difference -> { @project.project_memberships.where(user: @admin).count }, -1 do
      delete project_project_membership_path(@project, @admin) # @admin est le creator
    end
    assert_equal @admin, @project.reload.creator, "la trace du créateur reste ; c'est l'accès qui part"
  end

  test "la dernière personne du projet ne peut pas être retirée" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    @project.project_memberships.where.not(user: @admin).destroy_all

    assert_no_difference -> { @project.project_memberships.where(user: @admin).count } do
      delete project_project_membership_path(@project, @admin)
    end
    assert_equal I18n.t("flash.project_memberships.last_member"), flash[:alert]
  end

  # --- Groupes (ISC-46) -------------------------------------------------------

  test "l'écran affiche la grille des groupes du hub" do
    group = @hub.groups.create!(name: "Cercle Design")
    sign_in_as @admin
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_response :success
    assert_select "[data-testid=?]", "project-groups"
    assert_select "body", /#{group.name}/
  end

  test "un admin crée un groupe depuis l'écran Personnes du projet" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    assert_difference -> { @hub.groups.count }, 1 do
      post project_groups_path(@project), params: { group: { name: "Cercle Academy" } }
    end
    assert_response :redirect
  end

  # --- Bannière d'accès (#52 parité « Who's on this project? ») ---------------

  test "la bannière d'accès décrit l'accès invite_only et propose la bascule à un admin" do
    @project.update!(access: "invite_only")
    sign_in_as @admin
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_response :success
    assert_select "[data-testid=?]", "access-banner"
    # #744 — la bannière est devenue une PHRASE déclarative : « Ce projet est
    # sur invitation. Seules les personnes ci-dessous y ont accès. »
    assert_select "body", /Ce projet est sur invitation/
    # Un admin voit le bouton de bascule.
    assert_select "[data-testid=?]", "toggle-access"
  end

  test "un membre simple voit la bannière d'accès mais pas le bouton de bascule" do
    sign_in_as @member
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_select "[data-testid=?]", "access-banner"
    assert_select "[data-testid=?]", "toggle-access", false
  end

  test "un admin bascule l'accès du projet depuis la bannière" do
    @project.update!(access: "invite_only")
    sign_in_as @admin
    post switch_hub_path(@hub)

    patch project_path(@project), params: { project: { access: "all_access" } }
    assert_equal "all_access", @project.reload.access
  end

  # --- Notifications par projet (#52) ----------------------------------------

  test "une personne coupe puis réactive ses notifications pour le projet" do
    sign_in_as @member
    post switch_hub_path(@hub)
    pm = @project.project_memberships.find_by(user: @member)
    assert pm.notify, "notifications activées par défaut"

    patch project_person_notifications_path(@project)
    assert_not pm.reload.notify, "notifications coupées"

    patch project_person_notifications_path(@project)
    assert pm.reload.notify, "notifications réactivées"
  end

  test "le toggle de notifications n'affecte que sa propre membership" do
    sign_in_as @member
    post switch_hub_path(@hub)
    admin_pm = @project.project_memberships.find_by(user: @admin)

    patch project_person_notifications_path(@project)
    assert admin_pm.reload.notify, "la membership d'autrui n'est pas touchée"
  end

  # --- Invitation par e-mail (#52, revu par #780) ----------------------------

  # #780 — le champ « Nom » a disparu avec le second sélecteur : une personne
  # qu'on invite par e-mail n'a pas encore de nom, et en inventer un à sa place
  # n'apportait rien (le serveur ne lisait ce champ qu'à la création du compte).
  # Elle se nomme donc par son adresse jusqu'à ce qu'elle renseigne son profil.
  test "une invitée inconnue est créée sans nom et se nomme par son adresse" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { emails: "sans-nom@example.com", role: "member" }
    invited = User.find_by(email_address: "sans-nom@example.com")
    assert_nil invited.composed_name
    assert_equal "sans-nom@example.com", invited.display_name
    assert @project.members.exists?(invited.id)
  end

  # --- Ajouter les membres d'un groupe (#52, refondu par #1021) --------------

  # #1021 — le dépliant « Ou choisir dans un groupe » a disparu : il ajoutait les
  # personnes UNE PAR UNE, sans mémoire du groupe. Le geste de groupe vit
  # désormais dans la grille (`link-group`, cf. project_groups_web_test) ; ajouter
  # UNE personne reste possible par le sélecteur, qui propose tout le hub.
  test "un admin ajoute une personne d'un groupe qui n'est pas encore sur le projet" do
    outsider = User.create!(email_address: "cercle@example.com", full_name: "Cercle Membre", password: "secret123")
    @hub.memberships.create!(user: outsider, role: "member")
    group = @hub.groups.create!(name: "Cercle Academy")
    group.users << outsider
    sign_in_as @admin
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_select "[data-testid=?]", "invite-from-group", false
    assert_select "[data-testid=?]", "project-group-card" # la grille porte le geste

    assert_difference -> { @project.project_memberships.where(user: outsider).count }, 1 do
      post project_project_memberships_path(@project), params: { user_id: outsider.id }
    end
  end

  # --- Isolation hub ----------------------------------------------------------

  test "isolation hub : impossible de voir l'écran Personnes d'un projet d'un autre hub" do
    other_hub     = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Bosc", kind: "circle",
                                    access: "all_access", creator: users(:one))
    sign_in_as @admin
    post switch_hub_path(@hub) # hub actif = Wallonie

    get project_people_path(other_project)
    assert_response :not_found
  end

  test "isolation hub : on ne peut pas changer le rôle d'une membership d'un autre hub" do
    other = memberships(:one_catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub) # hub actif = Wallonie

    patch project_person_role_path(@project, other), params: { role: "member" }
    assert_response :not_found
  end

  # --- #780 — un seul sélecteur, dynamique et multiple ------------------------

  # Le cas qui a DÉCLENCHÉ l'issue : choisir une personne existante du hub et
  # valider. Avant, les deux champs étaient indépendants et seul l'email comptait
  # côté serveur — un nom choisi dans la liste échouait sur « email requis ».
  test "choisir une personne EXISTANTE du hub et valider l'ajoute au projet" do
    outsider = User.create!(email_address: "existante@example.com", full_name: "Ex Istante", password: "secret123")
    @hub.memberships.create!(user: outsider, role: "member")
    sign_in_as @admin
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { user_ids: [ outsider.id ], role: "member" }
    assert @project.members.exists?(outsider.id), "la personne choisie entre dans le projet"
  end

  test "un lot de personnes est ajouté d'un geste, et un e-mail part par personne" do
    a = User.create!(email_address: "lot-a@example.com", full_name: "Lot A", password: "secret123")
    b = User.create!(email_address: "lot-b@example.com", full_name: "Lot B", password: "secret123")
    [ a, b ].each { |u| @hub.memberships.create!(user: u, role: "member") }
    sign_in_as @admin
    post switch_hub_path(@hub)

    # Hors période calme (ISC-614), sans quoi les trois e-mails se taisent — ce
    # que le test ci-dessous vérifie sur le chemin du lot.
    travel_to Date.new(2026, 9, 10) do
      assert_enqueued_emails 3 do
        post project_people_path(@project),
             params: { user_ids: [ a.id, b.id ], emails: [ "lot-c@example.com" ], role: "member" }
      end
    end
    assert @project.members.exists?(a.id)
    assert @project.members.exists?(b.id)
    assert @project.members.exists?(User.find_by(email_address: "lot-c@example.com").id)
    assert_match(/3 personnes/, flash[:notice])
  end

  # L'invariant le plus important de la série : le passage au lot rend cet effet
  # de bord facile à introduire. Ajouter à un PROJET ne touche pas le rôle HUB.
  test "inviter au projet un admin du hub avec le rôle « membre » ne le rétrograde pas" do
    boss = User.create!(email_address: "boss-hub@example.com", full_name: "Boss Hub", password: "secret123")
    @hub.memberships.create!(user: boss, role: "admin")
    sign_in_as @admin
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { user_ids: [ boss.id ], role: "member" }
    assert @hub.memberships.find_by(user: boss).admin?, "le rôle hub d'un admin n'est jamais écrasé"
  end

  test "ajouter une personne déjà membre du projet ne duplique rien et ne lève pas" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    assert_no_difference -> { @project.project_memberships.count } do
      assert_enqueued_emails 0 do
        post project_people_path(@project), params: { user_ids: [ @member.id ], role: "member" }
      end
    end
    assert_response :redirect
  end

  # Échec partiel : une adresse qui ne tient pas debout ne doit pas emporter le lot.
  test "une adresse invalide est signalée, les autres personnes passent quand même" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { emails: [ "bonne@example.com", "pas-une-adresse" ], role: "member" }
    assert @project.members.exists?(User.find_by(email_address: "bonne@example.com").id)
    assert_nil User.find_by(email_address: "pas-une-adresse")
    assert_match(/pas-une-adresse/, flash[:notice])
  end

  test "un user_id d'un AUTRE hub est refusé, même posté directement" do
    other_hub = hubs(:catalunya)
    stranger = User.create!(email_address: "etranger@example.com", full_name: "Étranger", password: "secret123")
    other_hub.memberships.create!(user: stranger, role: "member")
    sign_in_as @admin
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { user_ids: [ stranger.id ], role: "member" }
    refute @project.members.exists?(stranger.id), "aucune fuite inter-hubs par un id forcé"
    refute @hub.users.exists?(stranger.id)
  end

  test "un membre simple ne peut pas inviter un LOT, même posté directement" do
    a = User.create!(email_address: "lot-refuse@example.com", full_name: "Lot Refusé", password: "secret123")
    @hub.memberships.create!(user: a, role: "member")
    sign_in_as @member
    post switch_hub_path(@hub)

    post project_people_path(@project), params: { user_ids: [ a.id ], emails: [ "aussi@example.com" ], role: "admin" }
    refute @project.members.exists?(a.id)
    assert_nil User.find_by(email_address: "aussi@example.com")
  end

  test "valider un lot vide redemande une personne plutôt que d'ajouter n'importe quoi" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    assert_no_difference -> { @project.project_memberships.count } do
      post project_people_path(@project), params: { user_ids: [ "" ], emails: [ "" ], role: "member" }
    end
    assert_match(/personne/i, flash[:alert])
  end

  # L'écran ne porte plus qu'UN champ de personne, et il garde son secours sans JS.
  test "l'écran ne porte plus deux champs de personne, et reste utilisable sans JS" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    get project_people_path(@project)
    assert_select "[data-testid=?]", "invite-name", false
    assert_select "[data-testid=?]", "invite-email", false
    assert_select "[data-testid=?]", "invite-people-input"
    assert_select "[data-testid=?]", "invite-people-fallback"
    assert_select "[data-testid=?]", "invite-people-fallback-email"
  end
end
