require "test_helper"

# v2 : les Sondages des Outils d'équipe (`/api/v1/my/polls`), pour l'écran
# React `/app/tools/polls`. La règle de l'écran v1 (`PollsController`) :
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

  def ecrire(verbe, chemin, params = nil)
    send(verbe, "/api/v1/my/#{chemin}", params: params, as: (params ? :json : nil), headers: { "Origin" => "http://www.example.com" })
  end

  def nouveau(kind: "dates", items: [ { date: "2026-11-14", start_time: "09:00", end_time: "12:00" }, { date: "2026-11-15" } ], **autres)
    { kind: kind, title: "Journée de greffe", description: "Au verger", closes_on: "", items: items,
      member_ids: [ members(:two_member).id ] }.merge(autres)
  end

  test "la liste : les plus récents d'abord, sorte, état, lignes, échéance, réponses, liens" do
    vieux = sondage!(kind: "questions", titre: "Ton avis sur la saison")
    vieux.update_column(:created_at, 2.days.ago)
    neuf = sondage!(closes_on: Date.current + 10)
    neuf.responses.new.record!(name: "Alice", values: { neuf.items.first.id => "yes" })
    connecter(@membre)

    l = lire("polls")["sondages"]
    assert_equal "2 sondages", l["compte"]
    assert_equal({ "nouveau" => "/app/tools/polls/new", "outils" => "/app/tools" }, l["actions"])
    assert_equal I18n.t("polls.subtitle"), l["sous_titre"]
    assert_equal [ neuf.id, vieux.id ], l["sondages"].map { |s| s["id"] }
    s = l["sondages"].first
    assert_equal [ "dates", "Trouver une date", true, "Ouvert", "2 dates", 1, "1 réponse", "/app/tools/polls/#{neuf.id}" ],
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

    f = lire("polls/#{poll.id}")["sondage"]
    assert_equal [ "Journée de greffe", "Au verger", 2, "2 réponses", false ], f.values_at("titre", "description", "reponses", "reponses_libelle", "gerable")
    assert_equal "http://www.example.com/poll/#{poll.token}", f["lien_public"]
    assert_equal true, f["j_ai_repondu"], "Two a répondu : le bouton devient « Modifier ma réponse »"
    assert_equal "/app/tools/polls/#{poll.id}/edit", f["liens"]["modifier"]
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

  test "j_ai_repondu ne vaut que pour la personne connectée" do
    poll = sondage!
    poll.responses.new(member: members(:two_member)).record!(name: "Two", values: { poll.items.first.id => "yes" })
    connecter(@admin)
    assert_equal false, lire("polls/#{poll.id}")["sondage"]["j_ai_repondu"]
  end

  test "la fiche d'un sondage de questions : les réponses écrites, question par question" do
    poll = sondage!(kind: "questions")
    theme, remarque = poll.items.to_a
    poll.responses.new.record!(name: "Alice", values: { theme.id => "La greffe" })
    connecter(@membre)

    f = lire("polls/#{poll.id}")["sondage"]
    assert_nil f["dates"]
    assert_equal [ [ "Quel thème ?", [ [ "Alice", "La greffe" ] ] ], [ "Une remarque ?", [] ] ],
                 f["questions"].map { |q| [ q["libelle"], q["reponses"].map { |r| [ r["nom"], r["texte"] ] } ] }
    assert_equal remarque.id, f["questions"].last["id"]
  end

  test "un simple membre lit mais ne clôture, ne rouvre ni ne supprime le sondage d'un autre" do
    poll = sondage!
    connecter(@membre)
    ecrire(:post, "polls/#{poll.id}/close")
    assert_response :forbidden
    assert_equal "poll_managers_only", JSON.parse(response.body)["error"]["code"]
    ecrire(:post, "polls/#{poll.id}/reopen")
    assert_response :forbidden
    assert_no_difference -> { Poll.count } do
      ecrire(:delete, "polls/#{poll.id}")
    end
    assert_response :forbidden
    assert poll.reload.open?
  end

  test "l'auteur gère son sondage : clôturer, rouvrir (la date limite passée s'efface), supprimer" do
    poll = sondage!(auteur: @membre)
    connecter(@membre)
    assert lire("polls/#{poll.id}")["sondage"]["gerable"]

    ecrire(:post, "polls/#{poll.id}/close")
    assert_response :success
    corps = JSON.parse(response.body)
    assert_equal [ false, "Clôturé" ], corps["sondage"].values_at("ouvert", "etat_libelle")
    assert_equal "Sondage clôturé : il ne prend plus de réponses.", corps["message"]

    poll.update_column(:closes_on, Date.current - 3)
    ecrire(:post, "polls/#{poll.id}/reopen")
    assert_response :success
    assert JSON.parse(response.body)["sondage"]["ouvert"]
    assert_nil poll.reload.closes_on

    assert_difference -> { Poll.count }, -1 do
      ecrire(:delete, "polls/#{poll.id}")
    end
    assert_response :success
    assert_equal "Sondage « Journée de greffe » supprimé.", JSON.parse(response.body)["message"]
  end

  test "un admin du hub et la coordination Academy gèrent tous les sondages" do
    poll = sondage!(auteur: @membre)
    connecter(@admin)
    assert lire("polls/#{poll.id}")["sondage"]["gerable"]
    ecrire(:post, "polls/#{poll.id}/close")
    assert_response :success

    autre = sondage!
    InterfaceGrant.create!(user: @membre, hub: @hub, interface: "academio", granted_by: @admin)
    connecter(@membre)
    assert lire("polls/#{autre.id}")["sondage"]["gerable"]
    ecrire(:post, "polls/#{autre.id}/close")
    assert_response :success
  end

  test "rien d'un autre hub : ni dans la liste, ni par son id, ni par un geste" do
    ailleurs = sondage!(hub: hubs(:catalunya), titre: "Ailleurs")
    connecter(@admin)
    assert_empty lire("polls")["sondages"]["sondages"]
    get "/api/v1/my/polls/#{ailleurs.id}"
    assert_response :not_found
    ecrire(:post, "polls/#{ailleurs.id}/close")
    assert_response :not_found
    assert_no_difference -> { Poll.count } do
      ecrire(:delete, "polls/#{ailleurs.id}")
    end
    assert_response :not_found
  end

  test "une écriture par le cookie venue d'une autre origine est refusée" do
    poll = sondage!
    connecter(@admin)
    post "/api/v1/my/polls/#{poll.id}/close", headers: { "Origin" => "https://ailleurs.exemple.org" }
    assert_response :forbidden
    assert poll.reload.open?
  end

  test "un jeton sans le scope projecto ne lit pas les sondages" do
    sondage!
    token = ApiToken.create!(user: @admin, hub: @hub, name: "Lentille seule", scopes: [ "academio" ])
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "academio") { |g| g.granted_by = @admin }
    get "/api/v1/my/polls", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body)["error"]["code"]
  end

  test "le formulaire d'un nouveau sondage : choisir la sorte, puis deux dates ou une question, les membres à inviter" do
    connecter(@membre)
    f = lire("polls/new")["formulaire"]
    assert_nil f["sorte"], "sans sorte, la page propose de choisir"
    assert_equal [ [ "dates", "Trouver une date" ], [ "questions", "Réponses libres" ] ], f["sortes"].map { |k| [ k["cle"], k["libelle"] ] }

    d = lire("polls/new?kind=dates")["formulaire"]
    assert_equal [ "dates", 2, nil ], [ d["sorte"], d["lignes"].size, d["id"] ]
    assert_equal "Les dates proposées", d["textes"]["lignes"]
    assert_equal "Ajouter une date", d["textes"]["ajouter"]
    assert_includes d["candidats"].map { |c| c["id"] }, members(:two_member).id
    assert_nil d["avertissement"]
    q = lire("polls/new?kind=questions")["formulaire"]
    assert_equal [ "questions", 1 ], [ q["sorte"], q["lignes"].size ]
  end

  test "tout membre crée un sondage : il en est l'auteur, ses dates et ses invités sont posés" do
    connecter(@membre)
    assert_difference -> { @hub.polls.count }, 1 do
      ecrire(:post, "polls", nouveau)
    end
    assert_response :created
    corps = JSON.parse(response.body)
    poll = @hub.polls.find(corps["sondage"]["id"])
    assert_equal [ @membre, "dates", 2, [ members(:two_member) ] ], [ poll.created_by, poll.kind, poll.items.count, poll.invited_members.to_a ]
    assert_equal "Sondage créé. Partage son lien !", corps["message"]
    assert corps["sondage"]["gerable"], "l'auteur gère son sondage"
  end

  test "sans date, rien n'est créé et l'erreur est dite ; un invité d'un autre hub est ignoré" do
    connecter(@membre)
    assert_no_difference -> { Poll.count } do
      ecrire(:post, "polls", nouveau(items: [ { date: "" } ]))
    end
    assert_response :unprocessable_content
    assert_includes JSON.parse(response.body)["error"]["messages"].join, "au moins une date"

    etranger = Member.create!(email: "etranger@exemple.org", name: "Étranger")
    ecrire(:post, "polls", nouveau(member_ids: [ etranger.id ]))
    assert_response :created
    assert_empty @hub.polls.find(JSON.parse(response.body)["sondage"]["id"]).invited_members
  end

  test "des lignes qui ne sont pas des objets sont refusées en 422 items_invalid, sans rien écrire" do
    connecter(@membre)
    assert_no_difference -> { Poll.count } do
      [ "texte", [ "2026-11-14" ], [ 1, 2 ] ].each do |items|
        ecrire(:post, "polls", nouveau(items: items))
        assert_response :unprocessable_content, items.inspect
        assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
      end
    end
    poll = sondage!(auteur: @membre)
    ecrire(:patch, "polls/#{poll.id}", { title: "Piraté", items: "texte" })
    assert_response :unprocessable_content
    assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
    assert_equal [ "Journée de greffe", 2 ], [ poll.reload.title, poll.items.count ]
  end

  test "modifier : le formulaire rempli, l'avertissement quand des réponses existent, la sorte ne change pas" do
    poll = sondage!(auteur: @membre)
    samedi = poll.items.first
    poll.responses.new.record!(name: "Alice", values: { samedi.id => "yes" })
    connecter(@membre)

    f = lire("polls/#{poll.id}/edit")["formulaire"]
    assert_equal [ poll.id, "dates", "Journée de greffe", "Au verger" ], f.values_at("id", "sorte", "titre", "description")
    assert_equal [ [ samedi.id, "2026-11-14", "09:00", "12:00" ] ], f["lignes"].first(1).map { |l| l.values_at("id", "date", "debut", "fin") }
    assert_equal [ members(:two_member).id ], f["invites"]
    assert_equal I18n.t("polls.form.answered_warning"), f["avertissement"]

    ecrire(:patch, "polls/#{poll.id}", { title: "Greffe d'hiver", kind: "questions", items: [ { id: samedi.id, date: "2026-11-14" } ], member_ids: [] })
    assert_response :success
    assert_equal "Sondage enregistré.", JSON.parse(response.body)["message"]
    poll.reload
    assert_equal [ "Greffe d'hiver", "dates", 1 ], [ poll.title, poll.kind, poll.items.count ]
    assert_empty poll.invited_members
    assert_equal 1, poll.responses.count, "la date gardée garde ses réponses"
  end

  test "un simple membre ne modifie pas le sondage d'un autre ; la coordination Academy, si" do
    poll = sondage!
    connecter(@membre)
    get "/api/v1/my/polls/#{poll.id}/edit"
    assert_response :forbidden
    ecrire(:patch, "polls/#{poll.id}", { title: "Piraté" })
    assert_response :forbidden
    assert_equal "Journée de greffe", poll.reload.title

    InterfaceGrant.create!(user: @membre, hub: @hub, interface: "academio", granted_by: @admin)
    ecrire(:patch, "polls/#{poll.id}", { title: "Greffe" })
    assert_response :success
    assert_equal "Greffe", poll.reload.title
  end

  test "un sondage d'un autre hub ne se modifie pas (404)" do
    ailleurs = sondage!(hub: hubs(:catalunya), titre: "Ailleurs")
    connecter(@admin)
    get "/api/v1/my/polls/#{ailleurs.id}/edit"
    assert_response :not_found
    ecrire(:patch, "polls/#{ailleurs.id}", { title: "Piraté" })
    assert_response :not_found
    assert_equal "Ailleurs", ailleurs.reload.title
  end

  test "les routes sont publiées dans l'OpenAPI" do
    paths = OpenapiGenerator.call["paths"]
    assert_equal %w[get post], paths["/my/polls"].keys.sort
    assert_equal %w[delete get patch], paths["/my/polls/{id}"].keys.sort
    assert paths["/my/polls/new"]["get"]
    assert paths["/my/polls/{id}/edit"]["get"]
    assert paths["/my/polls/{id}/close"]["post"]
    assert paths["/my/polls/{id}/reopen"]["post"]
  end
end
