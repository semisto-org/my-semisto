require "test_helper"

# A12 — Administratif › Frais kilométriques en API : ce que le tableau v1 sait
# et que l'API ne disait pas. L'exercice, les compteurs par statut, les totaux
# sur tout le filtre, le mode « tout le filtre » plafonné, la fiche du panneau
# (ce que la personne peut faire), l'édition d'UNE cellule avec la liste
# blanche v1, et le verrou d'exercice sur la pièce de remboursement.
class ApiAdministratioMileageClaimsTableauTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre de wallonie
    grant!(@admin, :administratio, hub: @hub)
    @auth = bearer(@admin)
  end

  def bearer(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "km-#{SecureRandom.hex(3)}", scopes: %w[administratio])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def note(km: 100, user: @member, period: "01-03/2026", journey: "Yvoir → Namur", created_at: Time.zone.local(2026, 3, 31, 12))
    @hub.mileage_claims.create!(user: user, kilometers: km, period: period, journey: journey, created_at: created_at)
  end

  def corps = response.parsed_body
  def code = corps.dig("error", "code")

  test "l'index : exercice, compteurs par statut, totaux sur tout le filtre ; la forme paginée ne change pas" do
    a = note(km: 100)
    b = note(km: 50.5)
    b.approve!(by: @admin)
    note(km: 10, created_at: Time.zone.local(2025, 12, 31, 12))

    get "/api/v1/administratio/mileage_claims", params: { year: 2026, limit: 1 }, headers: @auth
    assert_response :success
    assert_equal 1, corps["mileage_claims"].size
    assert_equal 2026, corps["year"]
    assert_equal({ "submitted" => 1, "approved" => 1, "paid" => 0, "rejected" => 0 }, corps["counts_by_status"])
    # La page n'a qu'une note, le pied compte les deux.
    assert_equal({ "count" => 2, "amount_cents" => 6_321, "kilometers" => 150.5 }, corps["totals"])
    assert_nil corps["capped"]

    get "/api/v1/administratio/mileage_claims", params: { year: 2026, status: "submitted" }, headers: @auth
    assert_equal [ a.id ], corps["mileage_claims"].map { _1["id"] }
    assert_equal 1, corps.dig("totals", "count")
    assert_equal 2, corps["counts_by_status"].values.sum, "les compteurs restent ceux de l'exercice, tous statuts"

    get "/api/v1/administratio/mileage_claims", headers: @auth
    assert_equal 3, corps.dig("totals", "count"), "sans year : toutes les années, comme avant"
  end

  test "all=true : tout le filtre sans pagination, plafonné, et le pied compte tout" do
    3.times { note(km: 1) }
    Api::V1::Administratio::MileageClaimsController.plafond = 2
    get "/api/v1/administratio/mileage_claims", params: { all: true, limit: 1 }, headers: @auth
    assert_equal [ 2, 2, true, 3 ], [ corps["mileage_claims"].size, corps["cap"], corps["capped"], corps.dig("totals", "count") ]
  ensure
    Api::V1::Administratio::MileageClaimsController.plafond = Api::V1::Administratio::MileageClaimsController::CAP
  end

  test "un membre ne voit que ses notes, dans les lignes comme dans les totaux" do
    note(km: 100)
    note(km: 7, user: @admin)
    grant!(@member, :administratio, hub: @hub)
    get "/api/v1/administratio/mileage_claims", params: { all: true }, headers: bearer(@member)
    assert_equal [ 1, 4_200 ], [ corps.dig("totals", "count"), corps.dig("totals", "amount_cents") ]
    assert corps["mileage_claims"].all? { _1["user_id"] == @member.id }
  end

  test "la fiche : ce que le porteur du jeton peut faire, la dépense liée, qui a décidé" do
    claim = note(km: 100)
    get "/api/v1/administratio/mileage_claims/#{claim.id}", headers: @auth
    fiche = corps["mileage_claim"]
    assert_equal "KM-#{claim.sequence_number}", fiche["reference"]
    assert_equal({ "edit" => true, "decide" => true, "pay" => false, "delete" => true, "edit_fields" => %w[period journey kilometers] }, fiche["can"])
    assert_nil fiche["expense"]

    claim.approve!(by: @admin)
    claim.mark_paid!(on: Date.new(2026, 4, 2))
    get "/api/v1/administratio/mileage_claims/#{claim.id}", headers: @auth
    fiche = corps["mileage_claim"]
    assert_equal [ true, false, false ], fiche["can"].values_at("edit", "decide", "pay")
    assert_equal %w[period journey], fiche.dig("can", "edit_fields")
    assert fiche["amount_locked"]
    assert_equal [ claim.reload.expense_id, 4_200, "paid" ], fiche["expense"].values_at("id", "total_incl_vat_cents", "status")
    assert_equal @admin.display_name, fiche["decided_by_name"]
  end

  test "une cellule : période, trajet, kilomètres ; le montant suit, la saisie française passe" do
    claim = note(km: 100)
    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "kilometers", value: "95,5" }, headers: @auth, as: :json
    assert_response :success
    assert_equal [ 95.5, 4_011 ], corps["mileage_claim"].values_at("kilometers", "amount_cents")

    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "period", value: "  04/2026 " }, headers: @auth, as: :json
    assert_equal "04/2026", claim.reload.period

    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "period", value: "" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal [ "invalid", "period" ], corps["error"].values_at("code", "field")
    assert corps.dig("error", "messages").any?
    assert_equal "04/2026", claim.reload.period

    # Ce que la cellule n'édite pas, l'API ne l'édite pas par cette porte.
    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "rate_cents", value: "1" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "field_not_editable", code
    assert_equal 42, claim.reload.rate_cents
  end

  test "une cellule : les refus de la v1 (note figée, kilomètres d'une note payée, trajet sur plusieurs lignes)" do
    claim = note(km: 100, journey: "Lundi : Yvoir\nMardi : Namur")
    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "journey", value: "Autre" }, headers: @auth, as: :json
    assert_equal "journey_multiline", code
    assert_includes claim.reload.journey, "\n"

    claim.approve!(by: @admin)
    claim.mark_paid!
    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "kilometers", value: "10" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "amount_locked", code
    assert_equal 100, claim.reload.kilometers.to_i

    # L'auteur ne modifie plus sa note une fois décidée.
    grant!(@member, :administratio, hub: @hub)
    patch "/api/v1/administratio/mileage_claims/#{claim.id}/field", params: { field: "period", value: "X" }, headers: bearer(@member), as: :json
    assert_response :forbidden
    assert_equal "not_editable", code

    # La note d'un autre membre n'existe pas pour lui.
    autre = note(km: 5, user: @admin)
    patch "/api/v1/administratio/mileage_claims/#{autre.id}/field", params: { field: "period", value: "X" }, headers: bearer(@member), as: :json
    assert_response :not_found
  end

  test "verrou d'exercice : la dépense de remboursement ne s'écrit pas dans un exercice clôturé" do
    claim = note(km: 100)
    claim.approve!(by: @admin)
    structure = claim.structure || Structure.default_for(@hub)
    @hub.fiscal_years.create!(structure: structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")

    post "/api/v1/administratio/mileage_claims/#{claim.id}/mark_paid", params: { paid_on: "2025-12-15" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert corps.dig("error", "messages").any?
    assert claim.reload.approved?
    assert_nil claim.expense_id

    post "/api/v1/administratio/mileage_claims/#{claim.id}/mark_paid", params: { paid_on: "2026-01-05" }, headers: @auth, as: :json
    assert_response :success
    assert claim.reload.paid?
  end

  test "les lignes portent les colonnes v1 : demandeur affiché, dépense, montant figé, cellules modifiables" do
    libre = note(km: 10, journey: "Yvoir → Namur")
    multi = note(km: 20, journey: "Lundi : Yvoir\nMardi : Namur")
    payee = note(km: 30)
    payee.approve!(by: @admin)
    payee.mark_paid!(on: Date.new(2026, 4, 2))

    get "/api/v1/administratio/mileage_claims", params: { all: true }, headers: @auth
    lignes = corps["mileage_claims"].index_by { _1["id"] }
    assert_equal @member.display_name, lignes[libre.id]["requester_display_name"]
    assert_nil lignes[libre.id]["expense"]
    assert_equal [ false, %w[period journey kilometers] ], lignes[libre.id].values_at("amount_locked", "edit_fields")
    assert_equal %w[period kilometers], lignes[multi.id]["edit_fields"]
    payee.reload
    assert_equal({ "id" => payee.expense_id, "name" => payee.expense.name }, lignes[payee.id]["expense"])
    assert_equal [ true, %w[period journey] ], lignes[payee.id].values_at("amount_locked", "edit_fields")

    # L'auteur : sa note à valider se modifie, sa note décidée plus du tout.
    grant!(@member, :administratio, hub: @hub)
    get "/api/v1/administratio/mileage_claims", params: { all: true }, headers: bearer(@member)
    lignes = corps["mileage_claims"].index_by { _1["id"] }
    assert_equal %w[period journey kilometers], lignes[libre.id]["edit_fields"]
    assert_equal [], lignes[payee.id]["edit_fields"]
  end

  test "une note sans compte affiche le nom repris de Notion" do
    externe = @hub.mileage_claims.create!(external_requester_name: "Camille Exemple", kilometers: 5, period: "2026")
    get "/api/v1/administratio/mileage_claims", params: { all: true }, headers: @auth
    ligne = corps["mileage_claims"].find { _1["id"] == externe.id }
    assert_equal "Camille Exemple", ligne["requester_display_name"]
  end

  test "le statut admin se lit une fois par requête, quel que soit le nombre de lignes" do
    requetes = lambda do
      n = 0
      compteur = ->(*, payload) { n += 1 if payload[:sql].include?("memberships") }
      ActiveSupport::Notifications.subscribed(compteur, "sql.active_record") do
        get "/api/v1/administratio/mileage_claims", params: { all: true }, headers: @auth
      end
      assert_response :success
      n
    end
    note(km: 1)
    avec_une = requetes.call
    6.times { note(km: 1) }
    assert_equal avec_une, requetes.call
  end

  test "le schéma OpenAPI publie la cellule et les nouveaux paramètres" do
    get "/api/v1/openapi.json", headers: @auth
    paths = corps["paths"]
    assert paths.dig("/administratio/mileage_claims/{id}/field", "patch")
    noms = paths.dig("/administratio/mileage_claims", "get", "parameters").map { _1["name"] }
    assert_includes noms, "year"
    assert_includes noms, "all"
  end
end
