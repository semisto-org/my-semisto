require "test_helper"

# v2 : les Sondages des Outils d'équipe (`/api/v1/my/sondages`), pour l'écran
# React `/app/outils/sondages`. La règle de l'écran v1 (`PollsController`) :
# tout membre du hub lit ; clôturer, rouvrir et supprimer restent à l'auteur,
# aux admins du hub et à la coordination Academy ; rien d'un autre hub.
class ApiMySondagesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @membre = users(:two) # simple membre de Wallonie
    @membre.interface_grants.destroy_all
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def sondage!(kind: "dates", auteur: @admin, hub: @hub, titre: "Journée de greffe", closes_on: nil)
    rows = kind == "dates" ? [ { date: "2026-11-14", start_time: "09:00", end_time: "12:00" }, { date: "2026-11-15" } ] : [ { label: "Quel thème ?" }, { label: "Une remarque ?" } ]
    poll = hub.polls.new(created_by: auteur)
    assert poll.apply({ kind: kind, title: titre, description: "Au verger", closes_on: closes_on }, rows: rows,
                      member_ids: (hub == @hub ? [ members(:two_member).id ] : []))
    poll
  end

  def lire(chemin)
    get "/api/v1/my/#{chemin}"
    assert_response :success
    JSON.parse(response.body)
  end

  def ecrire(verbe, chemin)
    send(verbe, "/api/v1/my/#{chemin}", headers: { "Origin" => "http://www.example.com" })
  end

  test "la liste : les plus récents d'abord, sorte, état, lignes, échéance, réponses, liens" do
    vieux = sondage!(kind: "questions", titre: "Ton avis sur la saison")
    vieux.update_column(:created_at, 2.days.ago)
    neuf = sondage!(closes_on: Date.current + 10)
    neuf.responses.new.record!(name: "Alice", values: { neuf.items.first.id => "yes" })
    connecter(@membre)

    l = lire("sondages")["sondages"]
    assert_equal "2 sondages", l["compte"]
    assert_equal({ "nouveau" => "/team-tools/polls/new", "outils" => "/team-tools" }, l["actions"])
    assert_equal [ neuf.id, vieux.id ], l["sondages"].map { |s| s["id"] }
    s = l["sondages"].first
    assert_equal [ "dates", "Trouver une date", true, "Ouvert", "2 dates", 1, "1 réponse", "/app/outils/sondages/#{neuf.id}" ],
                 s.values_at("sorte", "sorte_libelle", "ouvert", "etat_libelle", "lignes_libelle", "reponses", "reponses_libelle", "url")
    assert_match(/\Ajusqu'au /, s["jusqu_au"])
    q = l["sondages"].last
    assert_equal [ "Réponses libres", "2 questions", "Aucune réponse", nil ], q.values_at("sorte_libelle", "lignes_libelle", "reponses_libelle", "jusqu_au")
  end

  test "la fiche d'un sondage de dates : tableau Doodle, en tête, totaux, invités, lien public" do
    poll = sondage!
    samedi, dimanche = poll.items.to_a
    poll.responses.new.record!(name: "Alice", values: { samedi.id => "yes", dimanche.id => "maybe" })
    poll.responses.new(member: members(:two_member)).record!(name: "Two", values: { samedi.id => "yes" })
    connecter(@membre)

    f = lire("sondages/#{poll.id}")["sondage"]
    assert_equal [ "Journée de greffe", "Au verger", 2, "2 réponses", false ], f.values_at("titre", "description", "reponses", "reponses_libelle", "gerable")
    assert_equal "http://www.example.com/poll/#{poll.token}", f["lien_public"]
    assert_equal "/team-tools/polls/#{poll.id}/edit", f["liens"]["modifier"]
    c1, c2 = f["dates"]["colonnes"]
    assert_equal [ samedi.id, "14 nov.", "09:00–12:00", true, 2, 0 ], c1.values_at("id", "date", "heures", "en_tete", "oui", "peut_etre")
    assert_equal [ nil, false, 0, 1 ], c2.values_at("heures", "en_tete", "oui", "peut_etre")
    assert c1["jour"].present?
    assert_equal [ [ "Alice", %w[yes maybe] ], [ "Two", %w[yes no] ] ], f["dates"]["lignes"].map { |r| [ r["nom"], r["choix"] ] }
    assert_nil f["questions"]
    assert_equal [ { "id" => members(:two_member).id, "nom" => "Two", "a_repondu" => true } ], f["invites"]
    assert_equal "Supprimer « Journée de greffe » ?", f["suppression"]["titre"]
    assert_match(/Les 2 réponses reçues seront effacées/, f["suppression"]["impact"])
  end

  test "la fiche d'un sondage de questions : les réponses écrites, question par question" do
    poll = sondage!(kind: "questions")
    theme, remarque = poll.items.to_a
    poll.responses.new.record!(name: "Alice", values: { theme.id => "La greffe" })
    connecter(@membre)

    f = lire("sondages/#{poll.id}")["sondage"]
    assert_nil f["dates"]
    assert_equal [ [ "Quel thème ?", [ [ "Alice", "La greffe" ] ] ], [ "Une remarque ?", [] ] ],
                 f["questions"].map { |q| [ q["libelle"], q["reponses"].map { |r| [ r["nom"], r["texte"] ] } ] }
    assert_equal remarque.id, f["questions"].last["id"]
  end

  test "un simple membre lit mais ne clôture, ne rouvre ni ne supprime le sondage d'un autre" do
    poll = sondage!
    connecter(@membre)
    ecrire(:post, "sondages/#{poll.id}/close")
    assert_response :forbidden
    assert_equal "poll_managers_only", JSON.parse(response.body)["error"]["code"]
    ecrire(:post, "sondages/#{poll.id}/reopen")
    assert_response :forbidden
    assert_no_difference -> { Poll.count } do
      ecrire(:delete, "sondages/#{poll.id}")
    end
    assert_response :forbidden
    assert poll.reload.open?
  end

  test "l'auteur gère son sondage : clôturer, rouvrir (la date limite passée s'efface), supprimer" do
    poll = sondage!(auteur: @membre)
    connecter(@membre)
    assert lire("sondages/#{poll.id}")["sondage"]["gerable"]

    ecrire(:post, "sondages/#{poll.id}/close")
    assert_response :success
    corps = JSON.parse(response.body)
    assert_equal [ false, "Clôturé" ], corps["sondage"].values_at("ouvert", "etat_libelle")
    assert_equal "Sondage clôturé : il ne prend plus de réponses.", corps["message"]

    poll.update_column(:closes_on, Date.current - 3)
    ecrire(:post, "sondages/#{poll.id}/reopen")
    assert_response :success
    assert JSON.parse(response.body)["sondage"]["ouvert"]
    assert_nil poll.reload.closes_on

    assert_difference -> { Poll.count }, -1 do
      ecrire(:delete, "sondages/#{poll.id}")
    end
    assert_response :success
    assert_equal "Sondage « Journée de greffe » supprimé.", JSON.parse(response.body)["message"]
  end

  test "un admin du hub et la coordination Academy gèrent tous les sondages" do
    poll = sondage!(auteur: @membre)
    connecter(@admin)
    assert lire("sondages/#{poll.id}")["sondage"]["gerable"]
    ecrire(:post, "sondages/#{poll.id}/close")
    assert_response :success

    autre = sondage!
    InterfaceGrant.create!(user: @membre, hub: @hub, interface: "academio", granted_by: @admin)
    connecter(@membre)
    assert lire("sondages/#{autre.id}")["sondage"]["gerable"]
    ecrire(:post, "sondages/#{autre.id}/close")
    assert_response :success
  end

  test "rien d'un autre hub : ni dans la liste, ni par son id, ni par un geste" do
    ailleurs = sondage!(hub: hubs(:catalunya), titre: "Ailleurs")
    connecter(@admin)
    assert_empty lire("sondages")["sondages"]["sondages"]
    get "/api/v1/my/sondages/#{ailleurs.id}"
    assert_response :not_found
    ecrire(:post, "sondages/#{ailleurs.id}/close")
    assert_response :not_found
    assert_no_difference -> { Poll.count } do
      ecrire(:delete, "sondages/#{ailleurs.id}")
    end
    assert_response :not_found
  end

  test "une écriture par le cookie venue d'une autre origine est refusée" do
    poll = sondage!
    connecter(@admin)
    post "/api/v1/my/sondages/#{poll.id}/close", headers: { "Origin" => "https://ailleurs.exemple.org" }
    assert_response :forbidden
    assert poll.reload.open?
  end

  test "un jeton sans le scope projecto ne lit pas les sondages" do
    sondage!
    token = ApiToken.create!(user: @admin, hub: @hub, name: "Lentille seule", scopes: [ "academio" ])
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "academio") { |g| g.granted_by = @admin }
    get "/api/v1/my/sondages", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body)["error"]["code"]
  end

  test "les routes sont publiées dans l'OpenAPI" do
    paths = OpenapiGenerator.call["paths"]
    assert_equal %w[get], paths["/my/sondages"].keys
    assert_equal %w[delete get], paths["/my/sondages/{id}"].keys.sort
    assert paths["/my/sondages/{id}/close"]["post"]
    assert paths["/my/sondages/{id}/reopen"]["post"]
  end
end
