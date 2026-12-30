require "test_helper"

# Les pages v1 du portail My Semisto (`/my/*`) dont l'écran React existe
# redirigent vers lui (`RedirectionReact`, contrôleurs `MySemisto::*`).
#
#   · la table : chaque entrée du portail donne le chemin React attendu, avec les
#     paramètres emportés, et ce chemin est un écran qu'une session portail ouvre ;
#   · la requête : une session portail est renvoyée vers l'écran, le visiteur sans
#     compte vers la connexion, un id d'un autre hub reste un 404 ;
#   · ce qui doit rester en v1 y reste (envoi de fichier, écriture, page que l'écran
#     renvoie lui-même vers la v1, hôte dédié) ;
#   · la prise d'identité d'un admin connecté ouvre l'écran React du membre (interface unique).
#
# Les pages v1 restent servies sur l'hôte dédié : leur rendu est prouvé par les
# bancs qui incluent `PortailSurHoteDedie`.
class RedirectionsPortailTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @createur = users(:one)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @membre = Member.create!(email: "camille.portail@exemple.org", name: "Camille Portail", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: @membre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def entrer_par_le_portail(membre = @membre)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(membre) }
    assert cookies[:my_semisto_session].present?
  end

  def entrer_par_prise_d_identite(membre = @membre)
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(membre) }
    assert cookies[:my_semisto_impersonation].present?
  end

  def activite_du_hub(hub, nom)
    Project.create!(hub: hub, name: nom, kind: "academy", creator: @createur, academy_status: "confirmed")
  end

  # La personne est inscrite à l'activité : elle y a accès (jamais un 404).
  def inscrire(activite, membre = @membre)
    liste = activite.participant_list_root(creator: @createur)
    contact = Contact.find_or_create_by!(hub: activite.hub, member: membre) do |c|
      c.kind = "person"
      c.first_name = "Camille"
      c.last_name = "Portail"
      c.email = membre.email
    end
    Recording.compose!(bucket: activite, creator: @createur, parent: liste,
                       recordable: Participant.new(contact: contact, status: "registered"), title: "Camille")
    activite
  end

  def annonce_du_hub(hub, membre)
    MarketplaceListing.create!(hub: hub, member: membre, kind: "product", title: "Figuier greffé",
                               price_semos: "1", donation_euros: "20", unit: "le figuier", stock: 5,
                               location_kind: "pickup", location: "Beauvechain", forest_garden_pledge: true)
  end

  # [route v1, chemin React attendu] : les pages sans identifiant.
  LIGNES = [
    [ "/my", "/app" ],
    [ "/my/directory", "/app/member/directory" ],
    [ "/my/academy", "/app/member/activities" ],
    [ "/my/membership", "/app/member/membership" ],
    [ "/my/card", "/app/member/card" ],
    [ "/my/profile", "/app/member/profile" ],
    [ "/my/herbarium", "/app/member/herbarium" ],
    [ "/my/missions", "/app/member/missions" ],
    [ "/my/missions?q=serre&category=Eau&inconnu=1", "/app/member/missions?category=Eau&q=serre" ],
    [ "/my/semos", "/app/semos" ],
    [ "/my/semos/charter", "/app/semos/charter" ],
    [ "/my/semos/guide", "/app/semos/guide" ],
    [ "/my/semos/guide?q=don", "/app/semos/guide?q=don" ],
    [ "/my/semos/guide/faq", "/app/semos/guide/faq" ],
    [ "/my/marketplace", "/app/marketplace" ],
    [ "/my/marketplace/new", "/app/marketplace/new" ],
    [ "/my/marketplace/new?kind=rental&inconnu=1", "/app/marketplace/new?kind=rental" ],
    [ "/my/marketplace?filter=mine&kind=product&q=figuier", "/app/marketplace?filter=mine&kind=product&q=figuier" ],
    [ "/my/marketplace?pay=semos&validated=1&q=figuier&inconnu=1", "/app/marketplace?pay=semos&q=figuier&validated=1" ],
    [ "/my/notebooks", "/app/member/notebooks" ]
  ].freeze

  test "chaque page v1 du portail sans identifiant renvoie vers son écran React, en gardant ses paramètres" do
    entrer_par_le_portail
    LIGNES.each do |chemin, attendu|
      get chemin
      assert_response :redirect, chemin
      assert_equal attendu, URI(response.location).request_uri, chemin
      assert MemberApiToken.ecran?(URI(response.location).path), "#{chemin} doit viser un écran qu'une session portail ouvre"
    end
  end

  test "la table : chaque entrée du portail donne un chemin que la session portail ouvre" do
    cles = RedirectionReact::ENTREES.keys.select { |cle| cle.start_with?("my_semisto/") }
    assert_operator cles.size, :>=, 35
    cles.each do |cle|
      chemin = RedirectionReact.chemin(cle, { "chapitre" => "faq", "relais" => "4" }, id: 12)
      assert chemin == "/app" || chemin.start_with?("/app/"), cle
      assert MemberApiToken.ecran?(URI(chemin).path), "#{cle} : #{chemin}"
    end
  end

  test "la table : les chemins à identifiant et les paramètres renommés" do
    {
      "my_semisto/directory#member" => "/app/member/directory/12",
      "my_semisto/academy#show" => "/app/member/activities/12",
      "my_semisto/nouvelles#show" => "/app/news/12",
      "my_semisto/assemblies#show" => "/app/member/assemblies/12",
      "my_semisto/carnets#show" => "/app/member/notebooks/12",
      "my_semisto/mission_team#engagement" => "/app/member/missions/12/engagement",
      "my_semisto/missions#show" => "/app/member/missions/12",
      "my_semisto/missions#edit" => "/app/member/missions/12/edit",
      "my_semisto/experience#show" => "/app/member/experience/12",
      "my_semisto/experience#expenses" => "/app/member/experience/12/expenses",
      "my_semisto/trainer#show" => "/app/member/trainer/12",
      "my_semisto/marketplace#edit" => "/app/marketplace/12/edit",
      "my_semisto/experience#conversation" => "/app/member/experience/12/messages/4",
      "my_semisto/experience#attendance" => "/app/member/experience/12/attendance",
      "my_semisto/semos_outlets#show" => "/app/marketplace/semisto/12",
      "my_semisto/marketplace#show" => "/app/marketplace/12",
      "my_semisto/marketplace_orders#show" => "/app/marketplace/orders/12"
    }.each do |cle, attendu|
      assert_equal attendu, RedirectionReact.chemin(cle, { "relais" => "4" }, id: 12), cle
    end
    assert_equal "/app/semos/send?to=7", RedirectionReact.chemin("my_semisto/semos_transfers#new", { "a" => "7" })
    assert_equal "/app/marketplace/orders/12?paid=1", RedirectionReact.chemin("my_semisto/marketplace_orders#show", { "paid" => "1" }, id: 12)
    assert_equal "/app/member/missions/hero-month?hub_id=3", RedirectionReact.chemin("my_semisto/heroes_together#hero_month", { "hub_id" => "9" }, hub_id: 3)
    assert_equal "/app/semos/guide/a%20b", RedirectionReact.chemin("my_semisto/semos_guide#show", { "chapitre" => "a b" })
  end

  test "sans session, la porte d'entrée du portail : jamais l'écran React" do
    [ "/my", "/my/directory", "/my/semos", "/my/marketplace" ].each do |chemin|
      get chemin
      assert_response :redirect, chemin
      assert_match %r{/login}, response.location, chemin
      assert_no_match %r{/app/}, response.location, chemin
    end
  end

  test "un porteur de jardin hors de l'ASBL garde le refus vers son jardin, jamais l'écran React" do
    porteur = Member.for_email!("jean.porteur@exemple.org", name: "Jean Porteur")
    contact = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Porteur", email: porteur.email, member: porteur)
    jardin = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @createur, access: "all_access")
    ProjectHolder.create!(project: jardin, contact: contact, primary: true)
    assert porteur.design_holder?
    assert_not porteur.asbl_member?

    entrer_par_le_portail(porteur)
    get "/my/directory"
    assert_redirected_to "/my/designs"
  end

  test "la fiche d'une activité du hub renvoie vers son écran, celle d'un autre hub ou inconnue reste un 404" do
    entrer_par_le_portail
    mienne = inscrire(activite_du_hub(@hub, "Greffer ses fruitiers"))
    etrangere = activite_du_hub(@autre_hub, "Activité du Pays catalan")
    get "/my/academy/#{mienne.id}"
    assert_redirected_to "/app/member/activities/#{mienne.id}"
    get "/my/academy/#{etrangere.id}"
    assert_response :not_found
    get "/my/academy/0"
    assert_response :not_found
  end

  test "l'annonce d'un autre hub reste un 404, celle du hub renvoie vers son écran" do
    entrer_par_le_portail
    vendeur = members(:two_member)
    MemberEnrollment.find_or_create_by!(member: vendeur, hub: @hub) { |e| e.status = "active"; e.structure = structures(:semisto_asbl) }
    # Une annonce se publie dans un hub où le vendeur adhère.
    MemberEnrollment.find_or_create_by!(member: vendeur, hub: @autre_hub) { |e| e.status = "active" }
    ici = annonce_du_hub(@hub, vendeur)
    la_bas = annonce_du_hub(@autre_hub, vendeur)
    get "/my/marketplace/#{ici.id}"
    assert_redirected_to "/app/marketplace/#{ici.id}"
    get "/my/marketplace/#{la_bas.id}"
    assert_response :not_found
  end

  test "la page d'une mission du hub renvoie vers son écran ; celle d'un autre hub ou inconnue reste un 404 ; ?ancienne=1 garde la page v1" do
    entrer_par_le_portail
    ici = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2)
    la_bas = Mission.create!(hub: @autre_hub, title: "Mission du Pays catalan", places: 2)
    get "/my/missions/#{ici.id}"
    assert_redirected_to "/app/member/missions/#{ici.id}"
    get "/my/missions/#{ici.id}", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=mission-title]", text: "Tenir la grainothèque"
    get "/my/missions/#{la_bas.id}"
    assert_response :not_found
    get "/my/missions/#{la_bas.id}", params: { ancienne: 1 }
    assert_response :not_found
    get "/my/missions/0"
    assert_response :not_found
  end

  test "le formulaire d'une mission : l'admin du hub est renvoyé vers l'écran, un simple membre ou un autre hub gardent leur refus" do
    admin = members(:one_member) # admin de Wallonie
    simple = members(:two_member)
    ici = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2)
    # Un hub où ni l'admin de Wallonie ni personne d'ici n'adhère (l'admin adhère aussi au Pays catalan).
    ailleurs = Hub.create!(name: "Hub d'ailleurs", slug: "ailleurs-#{SecureRandom.hex(3)}")
    la_bas = Mission.create!(hub: ailleurs, title: "Mission d'ailleurs", places: 2)

    entrer_par_le_portail(admin)
    get "/my/missions/new"
    assert_redirected_to "/app/member/missions/new"
    get "/my/missions/#{ici.id}/edit"
    assert_redirected_to "/app/member/missions/#{ici.id}/edit"
    get "/my/missions/#{ici.id}/edit", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=mission-form]"
    get "/my/missions/#{la_bas.id}/edit"
    assert_response :not_found

    entrer_par_le_portail(simple)
    get "/my/missions/new"
    assert_response :not_found
    get "/my/missions/#{ici.id}/edit"
    assert_response :not_found
  end

  test "le profil renvoie vers son écran ; ?ancienne=1 et un formulaire refusé gardent la page v1" do
    entrer_par_le_portail
    get "/my/profile"
    assert_redirected_to "/app/member/profile"
    get "/my/profile", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=profile-form]"

    patch "/my/profile", params: { member: { email: members(:two_member).email } }
    assert_response :unprocessable_content, "le formulaire v1 refusé se réaffiche avec son erreur, il ne redirige pas"
    assert_select "[data-testid=profile-form]"
  end

  test "la prise d'identité renvoie aussi le profil et la mission vers l'écran React du membre" do
    mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2)
    sign_in_as users(:one)
    entrer_par_prise_d_identite
    get "/my/profile"
    assert_redirected_to "/app/member/profile"
    get "/my/missions/#{mission.id}"
    assert_redirected_to "/app/member/missions/#{mission.id}"
  end

  test "la marketplace filtrée par moyen de paiement ou validation renvoie vers l'écran, qui porte ces filtres ; ?ancienne=1 garde la page v1" do
    entrer_par_le_portail
    get "/my/marketplace?pay=donation"
    assert_redirected_to "/app/marketplace?pay=donation"
    get "/my/marketplace?validated=1"
    assert_redirected_to "/app/marketplace?validated=1"
    get "/my/marketplace", params: { pay: "donation", ancienne: 1 }
    assert_response :success
    get "/my/marketplace", params: { validated: "1", ancienne: 1 }
    assert_response :success
  end

  test "la liste des carnets renvoie vers l'écran même avec une proposition en brouillon, qui y dépose son manuscrit ; ?ancienne=1 garde la page v1" do
    entrer_par_le_portail
    Carnet.propose(member: @membre, hub: @hub, attributes: { title: "Les haies fruitières", description: "<div>Planter une haie.</div>" })
    assert Carnet.proposed_by_member(@membre).drafts.exists?
    get "/my/notebooks"
    assert_redirected_to "/app/member/notebooks"
    get "/my/notebooks", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=my-proposals]"
  end

  test "une écriture du portail ne se redirige jamais" do
    entrer_par_le_portail
    post "/my/logout"
    assert_no_match %r{/app/}, response.location.to_s
  end

  # Interface unique (2026-12-16) : un admin connecté à l'équipe qui prend l'identité
  # d'un membre entre dans l'app sur l'espace du MEMBRE. La session du portail ouverte
  # par la prise d'identité passe avant la sienne (`SpaController`), en lecture seule.
  test "la prise d'identité d'un admin connecté ouvre l'écran React du membre, pas le sien" do
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    sign_in_as users(:one)
    entrer_par_prise_d_identite
    get "/my/directory"
    assert_redirected_to "/app/member/directory"
    get "/app/member/directory"
    assert_response :success
    assert_includes response.body, %(<meta name="session-kind" content="member_only">)
    get "/app/projects"
    assert_redirected_to "/app", "les écrans d'équipe de l'admin restent fermés pendant la prise d'identité"
  ensure
    SpaController.html_path = html_avant
  end

  test "sur l'hôte dédié, /app n'existe pas : les pages restent servies, rien n'y est redirigé" do
    avant = ENV["MY_SEMISTO_HOST"]
    ENV["MY_SEMISTO_HOST"] = "my.semisto.example"
    host! "my.semisto.example"
    get "/auth/verify", params: { token: MySemisto::Token.login_link(@membre) }
    mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2)
    [ "/directory", "/academy", "/profile", "/missions/#{mission.id}" ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
  ensure
    avant.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = avant
  end

  # 2026-12-16 — une seule porte pour tout le monde (voir SingleSignInDoorTest).
  test "la page de connexion du portail mène à la porte unique" do
    get "/my/login"
    assert_redirected_to new_session_path
  end

  test "l'écran React ciblé s'ouvre avec la session du portail seule" do
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    entrer_par_le_portail
    get "/my/semos"
    follow_redirect!
    assert_response :success
    assert_includes response.body, %(<div id="root"></div>)
  ensure
    SpaController.html_path = html_avant if html_avant
  end
end
