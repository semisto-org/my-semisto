require "test_helper"

# #1160 — LE CYCLE DE VIE D'UN DEVIS PAR L'API, à parité avec l'écran.
#
# Ce que ce banc prouve, et qui ne se voit pas à l'œil : l'API ne peut plus
# poser `status=sent` en attribut nu — un devis « envoyé » sans événement
# d'activité, sans courriel au porteur et sans recette Administratio faisait
# mentir la page « Demandes », qui compte ses devis envoyés sur ce champ. Les
# trois gestes passent désormais par les MÊMES services que l'écran
# (`QuoteDispatch`, `QuoteAcceptance`, `QuoteVersioning`) — la preuve de parité
# relit le résultat de l'API dans l'écran, en session.
class ApiQuotesTest < ActionDispatch::IntegrationTest
  # Les trois portes, pour éprouver 401 / 403 / 404 en boucle plutôt que route
  # par route : une garde recopiée trois fois est une garde qui finit par
  # manquer sur la troisième.
  ACTIONS = %w[quote_send quote_accept quote_new_version].freeze

  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")

    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @design = Project.create!(hub: @hub, name: "Jardin-forêt Martin", kind: "design",
                              creator: @user, access: "all_access")
    @recording = compose_quote(@design)
  end

  # Un devis chiffré, comme l'écran le compose : le devis puis ses lignes, enfants
  # de spine.
  def compose_quote(design, version: 1, title: "Verger Martin", lines: [ { description: "Fourniture de plants", quantity: 10, unit: "plant", unit_price_cents: 1_250 } ])
    recording = Recording.compose!(bucket: design, creator: @user, title: title,
                                   recordable: Quote.new(version: version, status: "draft", vat_rate: "21"))
    lines.each_with_index do |line, index|
      Recording.compose!(bucket: design, creator: @user, parent: recording, title: line[:description],
                         recordable: QuoteLine.new(**line, position: index))
    end
    recording
  end

  def holder!(design = @design, email: "claire@example.org", primary: true)
    contact = design.hub.contacts.create!(kind: "person", first_name: "Claire", last_name: "Desmet", email: email)
    ProjectHolder.create!(project: design, contact: contact, primary: primary)
  end

  def quote = @recording.recordable.reload

  # ── Envoi ──────────────────────────────────────────────────────────────────

  test "l'envoi fait ce que fait l'écran : statut, événement, courriel, et il dit à qui" do
    bearer = holder!

    assert_enqueued_emails 1 do
      post "/api/v1/recordings/#{@recording.id}/quote_send", headers: @auth
    end
    assert_response :success

    assert_equal [ "sent", Date.current ], [ quote.status, quote.sent_on ]
    assert @recording.events.exists?(action: "quote_sent"), "l'envoi doit se lire dans l'activité du design"
    # Le rapprochement contact ↔ membre se fait à l'envoi : c'est lui qui ouvre
    # la porte du portail au porteur.
    assert_not_nil bearer.contact.reload.member_id

    body = JSON.parse(response.body)
    assert_equal({ "name" => "Claire Desmet", "email" => "claire@example.org" }, body["sent_to"])
    assert_nil body["warning"]
    assert_equal "sent", body.dig("recording", "quote", "status")
  end

  test "sans porteur l'envoi a lieu, mais il ne prétend pas avoir écrit à quelqu'un" do
    assert_no_enqueued_emails do
      post "/api/v1/recordings/#{@recording.id}/quote_send", headers: @auth
    end
    assert_response :success
    assert_equal "sent", quote.status

    body = JSON.parse(response.body)
    assert_nil body["sent_to"]
    assert_equal "no_holder", body["warning"], "la même alerte que l'écran affiche"
  end

  test "notify=false enregistre l'état sans réexpédier, et sent_on date un envoi fait ailleurs" do
    holder!

    assert_no_enqueued_emails do
      post "/api/v1/recordings/#{@recording.id}/quote_send",
           params: { notify: "false", sent_on: "2026-03-01" }, headers: @auth
    end
    assert_response :success
    assert_equal [ "sent", Date.new(2026, 3, 1) ], [ quote.status, quote.sent_on ]
    # Le porteur est nommé quand même : c'est bien à lui que l'offre est partie,
    # hors de l'app.
    assert_equal "claire@example.org", JSON.parse(response.body).dig("sent_to", "email")
  end

  test "la date du PREMIER envoi fait courir la validité, un renvoi ne la déplace pas" do
    holder!
    post "/api/v1/recordings/#{@recording.id}/quote_send", params: { sent_on: "2026-03-01" }, headers: @auth
    post "/api/v1/recordings/#{@recording.id}/quote_send", params: { sent_on: "2026-05-01" }, headers: @auth
    assert_response :success
    assert_equal Date.new(2026, 3, 1), quote.sent_on
  end

  test "un devis accepté ne se renvoie pas : 422 already_accepted, aucun courriel" do
    holder!
    post "/api/v1/recordings/#{@recording.id}/quote_accept", headers: @auth

    assert_no_enqueued_emails do
      post "/api/v1/recordings/#{@recording.id}/quote_send", headers: @auth
    end
    assert_response :unprocessable_entity
    assert_equal "already_accepted", JSON.parse(response.body).dig("error", "code")
    assert_equal "accepted", quote.status, "le statut ne redescend pas"
  end

  # ── Acceptation ────────────────────────────────────────────────────────────

  test "accepter dépose UNE recette brouillon dans Administratio, et le geste est idempotent" do
    assert_difference -> { Revenue.count }, 1 do
      post "/api/v1/recordings/#{@recording.id}/quote_accept", headers: @auth
    end
    assert_response :success

    assert_equal [ "accepted", "team", Date.current ], [ quote.status, quote.accepted_via, quote.accepted_on ]
    assert @recording.events.exists?(action: "quote_accepted")

    revenue_id = JSON.parse(response.body)["revenue_id"]
    assert_equal quote.revenue_id, revenue_id
    revenue = Revenue.find(revenue_id)
    assert_equal [ @design.id, "Verger Martin", 12_500, "draft" ],
                 [ revenue.project_id, revenue.name, revenue.amount_excl_vat_cents, revenue.status ]

    assert_no_difference -> { Revenue.count } do
      post "/api/v1/recordings/#{@recording.id}/quote_accept", headers: @auth
    end
    assert_response :success
    assert_equal revenue_id, JSON.parse(response.body)["revenue_id"]
  end

  test "accepted_on date un accord reçu ailleurs, et ne déplace jamais une date déjà posée" do
    post "/api/v1/recordings/#{@recording.id}/quote_accept", params: { accepted_on: "2026-02-14" }, headers: @auth
    assert_response :success
    assert_equal Date.new(2026, 2, 14), quote.accepted_on

    post "/api/v1/recordings/#{@recording.id}/quote_accept", params: { accepted_on: "2026-06-30" }, headers: @auth
    assert_equal Date.new(2026, 2, 14), quote.accepted_on
  end

  # ── Nouvelle version ───────────────────────────────────────────────────────

  test "la nouvelle version recopie les lignes dans l'ordre et laisse l'ancienne intacte" do
    source = compose_quote(@design, version: 3, title: "Verger Martin",
                           lines: [ { description: "Plants", quantity: 10, unit: "plant", unit_price_cents: 1_250 },
                                    { description: "Paillage", quantity: 2, unit: "m³", unit_price_cents: 4_000 } ])
    post "/api/v1/recordings/#{source.id}/quote_send", headers: @auth

    post "/api/v1/recordings/#{source.id}/quote_new_version", headers: @auth
    assert_response :created

    body = JSON.parse(response.body)["recording"]
    version = Recording.find(body["id"])
    assert_not_equal source.id, version.id
    assert_equal [ 4, "draft", "Verger Martin" ],
                 [ version.recordable.version, version.recordable.status, version.title ]
    assert_equal [ "Plants", "Paillage" ], version.recordable.lines.map(&:description)
    assert_equal 20_500, version.recordable.subtotal_cents, "10 × 12,50 € + 2 × 40,00 € suivent la nouvelle version"
    assert_equal "sent", source.recordable.reload.status, "un devis envoyé ne se réécrit pas"
    assert_equal 4, body.dig("quote", "version")
  end

  # ── Plus de contournement ──────────────────────────────────────────────────

  test "POST /recordings type=Quote refuse tout statut autre que draft" do
    assert_no_difference -> { Recording.where(recordable_type: "Quote").count } do
      post "/api/v1/recordings", params: { type: "Quote", project_id: @design.id, title: "Forcé", status: "sent" },
           headers: @auth
    end
    assert_response :unprocessable_entity
    assert_equal "use_quote_transitions", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings", params: { type: "Quote", project_id: @design.id, title: "Brouillon", status: "draft" },
         headers: @auth
    assert_response :created
    assert_equal "draft", JSON.parse(response.body).dig("recording", "quote", "status")
  end

  test "PATCH d'un devis refuse les quatre champs du cycle de vie, plutôt que de les ignorer" do
    { status: "accepted", sent_on: "2026-01-01", accepted_on: "2026-01-01", accepted_via: "holder" }.each do |field, value|
      assert_no_changes -> { quote.attributes.slice("status", "sent_on", "accepted_on", "accepted_via") } do
        patch "/api/v1/recordings/#{@recording.id}", params: { field => value }, headers: @auth
      end
      assert_response :unprocessable_entity, "#{field} doit être refusé, pas ignoré"
      body = JSON.parse(response.body)
      assert_equal "use_quote_transitions", body.dig("error", "code")
      assert_includes body.dig("error", "fields"), field.to_s
    end

    # Le reste du PATCH continue de marcher : on ne ferme que le cycle de vie.
    patch "/api/v1/recordings/#{@recording.id}", params: { title: "Verger Martin v1" }, headers: @auth
    assert_response :success
    assert_equal "Verger Martin v1", @recording.reload.title
  end

  # ── Lecture ────────────────────────────────────────────────────────────────

  test "la lecture d'un devis rend son cycle de vie, ses montants calculés et ses lignes" do
    holder!
    post "/api/v1/recordings/#{@recording.id}/quote_send", headers: @auth
    post "/api/v1/recordings/#{@recording.id}/quote_accept", headers: @auth

    get "/api/v1/recordings/#{@recording.id}", headers: @auth
    assert_response :success
    q = JSON.parse(response.body).dig("recording", "quote")

    assert_equal 1, q["version"]
    assert_equal "accepted", q["status"]
    assert_equal "team", q["accepted_via"]
    assert_equal Date.current.to_s, q["sent_on"]
    assert_equal Date.current.to_s, q["accepted_on"]
    assert_equal "21", q["vat_rate"]
    assert_equal 12_500, q["subtotal_cents"]
    assert_equal 15_125, q["total_cents"]
    assert_equal quote.revenue_id, q["revenue_id"]
    assert_equal false, q["sendable"], "un devis accepté ne se renvoie pas"
    assert_equal false, q["empty"]
    assert q.key?("accepted_by_name")
    assert q.key?("valid_until")
    assert_equal [ { "description" => "Fourniture de plants", "quantity" => 10.0, "unit" => "plant",
                     "unit_price_cents" => 1_250, "position" => 0 } ], q["lines"]

    # …et la liste dit la même chose que la fiche.
    get "/api/v1/recordings", params: { type: "Quote", project_id: @design.id }, headers: @auth
    list = JSON.parse(response.body)["recordings"].find { |r| r["id"] == @recording.id }
    assert_equal "accepted", list.dig("quote", "status")
    assert_equal 1, list.dig("quote", "lines").size
  end

  # ── Gardes ─────────────────────────────────────────────────────────────────

  test "sans jeton, les trois gestes répondent 401" do
    ACTIONS.each do |action|
      post "/api/v1/recordings/#{@recording.id}/#{action}"
      assert_response :unauthorized, action
    end
  end

  test "un jeton sans le scope projecto reçoit 403 insufficient_scope sur les trois gestes" do
    planto = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: %w[planto])
    header = { "Authorization" => "Bearer #{planto.raw_token}" }

    ACTIONS.each do |action|
      post "/api/v1/recordings/#{@recording.id}/#{action}", headers: header
      assert_response :forbidden, action
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    end
  end

  test "ISC-4 — un devis d'un autre hub répond 404 sur les trois gestes, et rien n'y bouge" do
    Membership.find_or_create_by!(user: @user, hub: @other_hub).update!(role: "admin")
    elsewhere = Project.create!(hub: @other_hub, name: "Hort de Vic", kind: "design",
                               creator: @user, access: "all_access")
    quote = compose_quote(elsewhere, lines: [])

    ACTIONS.each do |action|
      assert_no_difference -> { elsewhere.recordings.count } do
        post "/api/v1/recordings/#{quote.id}/#{action}", headers: @auth
      end
      assert_response :not_found, action
    end
    assert_equal "draft", quote.recordable.reload.status
  end

  test "un coordinateur non-membre du projet reçoit 403 coordination_read_only, jamais un 404" do
    Membership.find_or_create_by!(user: @other_one, hub: @hub).update_column(:role, "member")
    InterfaceGrant.find_or_create_by!(user: @other_one, hub: @hub, interface: "conceptio")
    private = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design",
                            creator: @user, access: "invite_only")
    quote = compose_quote(private, lines: [])
    token = ApiToken.create!(user: @other_one, hub: @hub, name: "coord", scopes: %w[projecto])
    header = { "Authorization" => "Bearer #{token.raw_token}" }

    ACTIONS.each do |action|
      post "/api/v1/recordings/#{quote.id}/#{action}", headers: header
      assert_response :forbidden, action
      assert_equal "coordination_read_only", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal "draft", quote.recordable.reload.status
  end

  test "un recording qui n'est pas un devis répond 422 not_a_quote" do
    todoset = Recording.compose!(bucket: @design, creator: @user, title: "Tâches", recordable: Todoset.new)
    todo = Recording.compose!(bucket: @design, creator: @user, parent: todoset, title: "Relancer", recordable: Todo.new)

    ACTIONS.each do |action|
      post "/api/v1/recordings/#{todo.id}/#{action}", headers: @auth
      assert_response :unprocessable_entity, action
      assert_equal "not_a_quote", JSON.parse(response.body).dig("error", "code")
    end
  end

  # ── Spec ───────────────────────────────────────────────────────────────────

  test "l'OpenAPI documente les trois routes et la restriction sur status" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    spec = JSON.parse(response.body)

    ACTIONS.each do |action|
      assert spec.dig("paths", "/recordings/{id}/#{action}", "post"), "/recordings/{id}/#{action} absent du spec"
    end

    creation = spec.dig("paths", "/recordings", "post", "parameters").find { |p| p["name"] == "status" }
    assert_match "use_quote_transitions", creation["description"]
    update = spec.dig("paths", "/recordings/{id}", "patch", "parameters").find { |p| p["name"] == "status" }
    assert_match "use_quote_transitions", update["description"]

    quote_schema = spec.dig("components", "schemas", "Recording", "properties", "quote", "properties")
    %w[version status sent_on accepted_on accepted_via accepted_by_name valid_until vat_rate
       subtotal_cents total_cents revenue_id sendable empty lines].each do |field|
      assert quote_schema.key?(field), "#{field} absent du schéma quote"
    end
  end

  # ── Preuve de parité : ce que l'API écrit, l'ÉCRAN le lit ──────────────────
  #
  # Un geste d'API qui écrirait dans un coin que l'écran ne lit pas n'aurait pas
  # fait le geste de l'écran. Le compteur « Devis envoyés » de la page
  # « Demandes » se calcule sur `status` — c'est exactement ce que l'ancien
  # contournement faisait mentir.
  test "parité — envoyé puis accepté par l'API se lit dans les écrans du design" do
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    holder!
    sign_in_as @user
    post switch_hub_path(@hub)

    get conceptio_requests_path
    assert_response :success
    assert_equal "0", css_select("[data-testid=requests-stats] dd")[2].text.strip

    post "/api/v1/recordings/#{@recording.id}/quote_send", headers: @auth
    assert_response :success

    get conceptio_requests_path
    assert_equal "1", css_select("[data-testid=requests-stats] dd")[2].text.strip,
                 "la page « Demandes » doit compter le devis envoyé par l'API"

    assert_difference -> { Revenue.where(project: @design, status: "draft").count }, 1 do
      post "/api/v1/recordings/#{@recording.id}/quote_accept", headers: @auth
    end
    assert_response :success

    get project_quote_path(@design, @recording)
    assert_response :success
    assert_select "[data-testid=quote-billed]", 1, "la fiche doit dire que la recette est déposée"
    get project_quotes_path(@design)
    assert_select "[data-testid=quote-#{@recording.id}]", text: /Accepté le/
  end
end
