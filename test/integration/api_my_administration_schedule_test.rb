require "test_helper"

# v2 : l'Échéancier d'Administratif (`/api/v1/my/administration/deadlines`), pour
# l'écran React `/app/administration/deadlines`. Le calcul est celui de la v1
# (`AdministrativeCalendar`) ; la garde est celle de la v1 (lentille
# administratio dans le hub) ; les gestes sont ceux de l'écran v1 (fait, sans
# objet, écarter pour la structure, échéance propre, remettre à faire).
class ApiMyAdministrationScheduleTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two)
    @semisto = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
    [ @admin, @member ].each { |u| InterfaceGrant.create!(user: u, interface: "administratio", hub: @hub) }
    @year = Date.current.year
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def read(params = {})
    get "/api/v1/my/administration/deadlines", params: { structure_id: @semisto.id, fiscal_year: @year }.merge(params)
    assert_response :success
    JSON.parse(response.body)["schedule"]
  end

  def due_dates(e) = e["month"].flat_map { |m| m["due_dates"] }
  def row(e, key, period = "") = due_dates(e).find { |x| x["key"] == key && x["period"] == period }

  def write(verb, path, body)
    send(verb, "/api/v1/my/administration/deadlines#{path}", params: body, as: :json, headers: ORIGIN)
    JSON.parse(response.body) if response.body.present?
  end

  test "sans la lentille administratio, rien" do
    InterfaceGrant.where(user: @member).destroy_all
    sign_in(@member)
    get "/api/v1/my/administration/deadlines"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    write(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @year, status: "done" })
    assert_response :forbidden
    assert_not AdministrativeDeadline.exists?
  end

  test "les obligations sont celles de la v1, mois par mois, la TVA seulement là où elle s'applique" do
    sign_in(@member)
    e = read
    calendar = AdministrativeCalendar.new(@semisto, @year)
    assert_equal calendar.items.map(&:id), due_dates(e).map { |x| x["id"] }
    assert_equal calendar.items.map { |i| i.state.to_s }, due_dates(e).map { |x| x["state"] }
    assert_equal 4, due_dates(e).count { |x| x["key"] == "vat_return" }
    assert_equal 1, due_dates(e).count { |x| x["key"] == "client_listing" }
    assert_equal 1, due_dates(e).count { |x| x["key"] == "general_assembly" }
    assert_equal({ "id" => @semisto.id, "name" => @semisto.name }, e["structure"])
    assert_equal @year, e["fiscal_year"]["year"]
    assert_equal @semisto.id, e.dig("context", "structure", "id")
    assert_equal @year, e.dig("context", "fiscal_year")
    assert_nil e["franchise"]
    c = calendar.counts
    assert_equal [ c[:done], c[:open], c[:late], c[:not_applicable], calendar.progress ],
                 e["counts"].values_at("done", "to_do", "overdue", "without_object", "progress")
    t3 = row(e, "vat_return", "T3")
    assert_equal "Déclaration TVA #{VatReturn::Quarter.new(@year, 3).label}", t3["title"]
    assert_match %r{\A/app/administration/vat\?}, t3["link"], "la TVA du trimestre s'ouvre dans l'écran v2"
    assert_includes t3["link"], "quarter=#{@year}-T3"
    assert t3["gestures"]["done"]
    assert_not t3["gestures"]["dismiss"], "la déclaration TVA ne s'écarte pas"
    assert row(e, "patrimony_tax")["gestures"]["dismiss"]
    assert_equal e["month"].map { |m| m["key"] }, e["month"].map { |m| m["key"] }.uniq

    f = read(structure_id: @yggdrasil.id)
    assert_match(/franchise de TVA/, f["franchise"])
    assert_empty due_dates(f).select { |x| %w[vat_return client_listing].include?(x["key"]) }
  end

  test "une structure d'un autre hub ne sélectionne rien ; une écriture vers elle, ou vers sa ligne, est un 404" do
    other = structures(:catalunya_default)
    other_row = AdministrativeDeadline.create!(hub: hubs(:catalunya), structure: other, key: "custom", year: @year, title: "Ailleurs", due_on: Date.new(@year, 5, 1), status: "todo")
    sign_in(@admin)
    e = read(structure_id: other.id)
    assert_equal @semisto.id, e["structure"]["id"], "la structure par défaut du hub"

    write(:post, "", { structure_id: other.id, key: "client_listing", year: @year, status: "done" })
    assert_response :not_found
    write(:patch, "/#{other_row.id}", { status: "done" })
    assert_response :not_found
    write(:delete, "/#{other_row.id}", {})
    assert_response :not_found
    assert_equal "todo", other_row.reload.status
  end

  test "fait, sans objet, remettre à faire : la même ligne, l'échéancier recalculé et le message de la v1" do
    sign_in(@member)
    r = write(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @year, period: "", status: "done", done_on: "#{@year + 1}-03-02", notes: "  Déposé sur Intervat  " })
    assert_response :created
    assert_equal "Échéance marquée faite.", r["message"]
    row = AdministrativeDeadline.find_by!(structure: @semisto, key: "client_listing", year: @year)
    assert_equal [ "done", Date.new(@year + 1, 3, 2), @member, "Déposé sur Intervat" ], [ row.status, row.done_on, row.done_by, row.notes ]
    l = row(r["schedule"], "client_listing")
    assert_equal [ "done", "manual", row.id, "Déposé sur Intervat" ], l.values_at("state", "source", "row_id", "note")
    assert_match(/Coché le 02\/03\/#{@year + 1} par/, l["origin"])
    assert l["gestures"]["reopen"]
    assert_not l["gestures"]["done"]

    r = write(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @year, period: "", status: "not_applicable" })
    assert_response :success
    assert_equal 1, AdministrativeDeadline.where(structure: @semisto, key: "client_listing").count
    assert_equal [ "not_applicable", nil ], [ row.reload.status, row.done_on ]
    assert_equal "Déclaré sans objet", row(r["schedule"], "client_listing")["origin"]

    r = write(:delete, "/#{row.id}", {})
    assert_response :success
    assert_equal "Échéance remise à faire.", r["message"]
    assert_not AdministrativeDeadline.exists?(row.id)
    assert_includes %w[todo soon late], row(r["schedule"], "client_listing")["state"]
  end

  test "écarter pour la structure : tous les exercices, et réactiver" do
    sign_in(@admin)
    r = write(:post, "", { structure_id: @semisto.id, key: "patrimony_tax", year: 0, period: "", status: "not_applicable", fiscal_year: @year })
    assert_response :created
    assert_equal "Cette obligation ne s'affichera plus pour la structure.", r["message"]
    assert_equal @year, r["schedule"]["fiscal_year"]["year"]
    assert_nil row(r["schedule"], "patrimony_tax")
    exclusion = AdministrativeDeadline.find_by!(structure: @semisto, key: "patrimony_tax", year: 0)
    assert_equal [ { "key" => "patrimony_tax", "label" => "Taxe sur le patrimoine", "row_id" => exclusion.id } ], r["schedule"]["dismissed"]
    assert_nil row(read(fiscal_year: @year - 1), "patrimony_tax")

    write(:delete, "/#{exclusion.id}?exercice=#{@year}", {})
    assert_response :success
    assert row(read, "patrimony_tax")
  end

  test "une échéance propre : ajoutée, cochée, remise à faire, modifiée, supprimée ; refusée sans titre" do
    sign_in(@member)
    r = write(:post, "", { structure_id: @semisto.id, key: "custom", year: @year, title: "", due_on: "" })
    assert_response :unprocessable_content
    assert_equal "invalid", r.dig("error", "code")
    assert r.dig("error", "fields", "title").present?
    assert r.dig("error", "fields", "due_on").present?

    r = write(:post, "", { structure_id: @semisto.id, key: "custom", year: @year, title: "Déposer les statuts modifiés", due_on: "#{@year}-05-15", notes: "Au greffe" })
    assert_response :created
    assert_equal "Échéance ajoutée.", r["message"]
    own = AdministrativeDeadline.find_by!(structure: @semisto, key: "custom")
    l = due_dates(r["schedule"]).find { |x| x["id"] == "custom-#{own.id}" }
    assert_equal [ "Déposer les statuts modifiés", "Au greffe", true, "#{@year}-05-15" ], l.values_at("title", "detail", "own", "due_date")
    assert l["gestures"].values_at("done", "edit", "delete_item").all?

    r = write(:patch, "/#{own.id}", { status: "done", done_on: "#{@year}-05-10" })
    assert_response :success
    assert_equal [ "done", @member ], [ own.reload.status, own.done_by ]
    assert due_dates(r["schedule"]).find { |x| x["id"] == "custom-#{own.id}" }["gestures"]["reopen"]

    write(:patch, "/#{own.id}", { status: "todo" })
    assert_equal [ "todo", nil ], [ own.reload.status, own.done_on ]

    write(:patch, "/#{own.id}", { title: "Statuts au greffe", due_on: "#{@year}-06-01", key: "vat_return", year: 1999 })
    own.reload
    assert_equal [ "Statuts au greffe", Date.new(@year, 6, 1), "custom", @year ], [ own.title, own.due_on, own.key, own.year ]

    r = write(:delete, "/#{own.id}", {})
    assert_equal "Échéance supprimée.", r["message"]
    assert_not AdministrativeDeadline.exists?(own.id)
  end

  test "un état refusé par le modèle se dit en 422, rien n'est écrit" do
    sign_in(@admin)
    r = write(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @year, status: "todo" })
    assert_response :unprocessable_content
    assert r.dig("error", "messages").any?
    write(:post, "", { structure_id: @semisto.id, key: "inventee", year: @year, status: "done" })
    assert_response :unprocessable_content
    assert_not AdministrativeDeadline.exists?
  end

  test "l'échéancier figure dans la barre, en v2" do
    sign_in(@admin)
    entry = read["bar"]["groups"].flat_map { |g| g["entries"] }.find { |x| x["key"] == "deadlines" }
    assert_match %r{\A/app/administration/deadlines\?}, entry["url"]
  end

  test "un exercice, un subside et le listing TVA s'ouvrent dans leur écran React" do
    fy = @hub.fiscal_years.create!(structure: @semisto, starts_on: Date.new(@year, 1, 1), ends_on: Date.new(@year, 12, 31))
    funder = @hub.contacts.create!(kind: "organisation", organisation_name: "Région wallonne (essai)")
    subsidy = @hub.subsidies.create!(structure: @semisto, funder: funder, title: "Biodiversité (essai)", status: "granted",
                                     granted_cents: 1_000_00, report_due_on: Date.new(@year, 6, 30))
    sign_in(@member)
    e = read

    fiscal_year = Rack::Utils.parse_query(URI(row(e, "close_fiscal_year")["link"]).query)
    assert_match %r{\A/app/administration/fiscal-years\?}, row(e, "close_fiscal_year")["link"]
    assert_equal({ "record" => fy.id.to_s, "structure_id" => @semisto.id.to_s, "fiscal_year" => @year.to_s }, fiscal_year)
    %w[general_assembly accounts_filing].each do |key|
      assert_equal row(e, "close_fiscal_year")["link"], row(e, key)["link"], "#{key} ouvre la fiche v2 de l'exercice"
    end

    s = row(e, "subsidy_report", "subsidy-#{subsidy.id}")
    assert_match %r{\A/app/administration/subsidies\?}, s["link"]
    assert_equal({ "record" => subsidy.id.to_s, "structure_id" => @semisto.id.to_s, "fiscal_year" => @year.to_s },
                 Rack::Utils.parse_query(URI(s["link"]).query))

    assert_match %r{\A/app/administration/governance\?}, row(e, "ubo_confirmation")["link"], "la gouvernance a son écran v2"
    assert_match %r{\A/app/administration/vat/listing\?}, row(e, "client_listing")["link"], "le listing TVA a son écran React"
    assert_no_match %r{/administratio/}, row(e, "client_listing")["link"]
  end
end
