require "test_helper"

# v2 : les Membres de l'ASBL en React. La liste (`/api/v1/my/administration/members`,
# filtres type et cotisation de la v1, cotisations à régler en pied), la fiche du
# tiroir (`…/membres/:id`), la cellule (date d'adhésion, domicile) et les
# adresses e-mail ; les gestes de la fiche passent par l'API existante
# `/administratio/members/:id/…`. Le registre des membres est un registre légal :
# un changement de type AJOUTE une ligne datée, il ne réécrit jamais l'histoire.
class ApiMyAdministrationMembersTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/members".freeze
  ACTIONS = "/api/v1/administratio/members".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # les pièces du décor sont datées de 2026
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def member(email, name:, amount: nil, type: "adherent", hub: @hub)
    enrollment = MemberEnrollment.create!(member: Member.create!(email: email, name: name, locale: "fr"),
                                          hub: hub, status: "active", joined_on: Date.new(2026, 3, 1), membership_type: type)
    if amount
      enrollment.membership_fees.create!(hub: hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                         amount_cents: amount, source: "paid_online", status: "pending")
    end
    enrollment
  end

  def row(body, id) = body["rows"].find { _1["id"] == id }

  test "sans le grant administratio : 403" do
    e = member("zoe@exemple.org", name: "Zoé Exemple")
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{e.id}"
    assert_response :forbidden
    patch "#{URL}/#{e.id}/field", params: { field: "address", value: "Rue Exemple 1" }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
  end

  test "la liste : triée par nom, filtres de la v1, cotisations à régler en pied, barre vers la v2" do
    anna = member("anna@exemple.org", name: "Anna Exemple", amount: 20_00)
    bruno = member("bruno@exemple.org", name: "bruno Exemple", amount: 35_00, type: "effectif")
    get URL
    assert_response :success
    body = response.parsed_body["administration_members"]
    assert_equal @hub.member_enrollments.count, body["total"]
    names = body["rows"].map { _1["member"] }
    assert_equal names.sort_by(&:downcase), names
    assert_equal body["rows"].sum { _1["fee_due"].to_i }, body.dig("totals", "fee_due")
    assert_operator body.dig("totals", "fee_due"), :>=, 55_00
    a = row(body, anna.id)
    assert_equal({ "key" => "pending", "label" => "À régler" }, a["fee"].slice("key", "label"))
    assert_equal 20_00, a["fee_due"]
    assert_equal "2026-03-01", a["joined_on"]
    assert_equal "members", body.dig("columns", "table")
    assert_includes body.dig("columns", "required"), "member"
    entry = body.dig("bar", "groups").flat_map { _1["entries"] }.find { _1["key"] == "members" }
    assert_match %r{\A/app/administration/members\?}, entry["url"]
    assert_equal({ "promote" => "/app/administration/members/promote", "fee_scale" => "/app/administration/members/fee-scale" }, body["links"].slice("promote", "fee_scale"))
    assert_equal %w[new_item promote fee_scale], body["links"].keys

    get URL, params: { membership_type: "effectif" }
    body = response.parsed_body["administration_members"]
    assert_equal "effectif", body.dig("filters", "membership_type")
    assert(body["rows"].all? { _1.dig("type", "key") == "effectif" })
    assert row(body, bruno.id)

    get URL, params: { fee_status: "pending", membership_type: "inconnu" }
    body = response.parsed_body["administration_members"]
    assert_nil body.dig("filters", "membership_type"), "un type inconnu est ignoré"
    assert(body["rows"].all? { _1.dig("fee", "key") == "pending" })
    assert row(body, anna.id)
  end

  test "la cellule : date d'adhésion et domicile, avec les refus de la v1" do
    e = member("emile@exemple.org", name: "Émile Exemple")
    patch "#{URL}/#{e.id}/field", params: { field: "joined_on", value: "2025-09-20" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "2025-09-20", response.parsed_body.dig("row", "joined_on")
    assert_equal Date.new(2025, 9, 20), e.reload.joined_on

    patch "#{URL}/#{e.id}/field", params: { field: "joined_on", value: "20/09/2025" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "joined_on", response.parsed_body.dig("error", "field")
    assert_match(/\AMembre depuis : /, response.parsed_body.dig("error", "messages", 0))

    patch "#{URL}/#{e.id}/field", params: { field: "address", value: "  Rue des Sources 4, 5530 Yvoir " }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "Rue des Sources 4, 5530 Yvoir", e.member.reload.address

    e.member.update!(address: "Rue Exemple 1\n5000 Namur")
    patch "#{URL}/#{e.id}/field", params: { field: "address", value: "Ailleurs" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "Rue Exemple 1\n5000 Namur", e.member.reload.address, "un domicile sur plusieurs lignes se corrige dans le registre"

    patch "#{URL}/#{e.id}/field", params: { field: "membership_type", value: "effectif" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "adherent", e.reload.membership_type, "le type change par un geste daté, jamais en cellule"
  end

  test "la fiche : le changement de type AJOUTE une ligne datée au journal, sans réécrire l'histoire" do
    e = member("fanny@exemple.org", name: "Fanny Exemple")
    patch "#{ACTIONS}/#{e.id}/change_type", params: { membership_type: "effectif", effective_on: "2026-10-01" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    patch "#{ACTIONS}/#{e.id}/change_type", params: { membership_type: "adherent", effective_on: "2026-11-15" }, as: :json, headers: SAME_ORIGIN
    assert_response :success

    get "#{URL}/#{e.id}"
    assert_response :success
    record = response.parsed_body["member"]
    assert_equal "Fanny Exemple", record["name"]
    assert_equal "adherent", record.dig("type", "key")
    assert_equal [ %w[Adhérent 2026-03-01], %w[Effectif 2026-10-01], %w[Adhérent 2026-11-15] ],
                 record["journal_types"].map { [ _1["type"], _1["effective_on"] ] }
    assert_equal "effectif", e.reload.membership_type_on(Date.new(2026, 10, 31)), "le type à une date passée se relit tel quel"
  end

  test "la cotisation : marquée payée à la date saisie, rappel un par un" do
    e = member("gaston@exemple.org", name: "Gaston Exemple", amount: 20_00)
    get "#{URL}/#{e.id}"
    to_settle = response.parsed_body.dig("member", "to_settle")
    assert_equal 20_00, to_settle["amount_cents"]
    assert to_settle["possible_reminder"]
    assert_nil to_settle["reminder_on"]

    assert_enqueued_email_with MembershipMailer, :reminder, args: [ e.membership_fees.sole ] do
      post "#{ACTIONS}/#{e.id}/send_fee_reminder", as: :json, headers: SAME_ORIGIN
    end
    assert_response :success
    get "#{URL}/#{e.id}"
    assert_equal Date.current.iso8601, response.parsed_body.dig("member", "to_settle", "reminder_on")

    # Une date qui n'est pas AAAA-MM-JJ est refusée, pas devinée (« 3 » n'est pas le 3 du mois).
    patch "#{ACTIONS}/#{e.id}/mark_fee_paid", params: { paid_on: "3" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "pending", e.membership_fees.sole.reload.status
    patch "#{ACTIONS}/#{e.id}/mark_fee_paid", params: { paid_on: "2026-10-15" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    get "#{URL}/#{e.id}"
    record = response.parsed_body["member"]
    assert_nil record["to_settle"]
    assert_equal "2026-10-15", record.dig("membership_fees", 0, "paid_on")
    assert_equal "current", record.dig("membership_fee", "key")
  end

  test "le registre : domicile et sortie datée, la sortie exige une décision" do
    e = member("hugo@exemple.org", name: "Hugo Exemple")
    patch "#{ACTIONS}/#{e.id}/update_registry", params: { address: "Rue Exemple 2", left_on: "2026-11-30", leave_reason: "" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_nil e.reload.left_on
    assert_predicate e.member.reload.address, :blank?, "rien n'est écrit quand la sortie est refusée"

    patch "#{ACTIONS}/#{e.id}/update_registry", params: { address: "Rue Exemple 2", left_on: "2026-11-30", leave_reason: "demission" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    get "#{URL}/#{e.id}"
    register = response.parsed_body.dig("member", "register")
    assert_equal "Rue Exemple 2", register["address"]
    assert_equal "2026-11-30", register["left_on"]
    assert_equal "demission", register["leave_reason"]
    assert register["reason"].present?
  end

  test "les adresses e-mail d'un membre sans compte (admin du hub) : ajout à confirmer, renvoi, principale refusée tant que non confirmée, retrait" do
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    e = member("ines@exemple.org", name: "Inès Exemple")
    get "#{URL}/#{e.id}"
    assert_nil response.parsed_body.dig("member", "addresses", "refusal")
    post "#{URL}/#{e.id}/addresses", params: { email: "ines.bis@exemple.org" }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    secondary = response.parsed_body.dig("member", "addresses", "secondary").sole
    assert_equal({ "email" => "ines.bis@exemple.org", "confirmed" => false }, secondary.slice("email", "confirmed"))

    post "#{URL}/#{e.id}/addresses", params: { email: "pas-une-adresse" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert response.parsed_body.dig("error", "fields", "email").present?

    post "#{URL}/#{e.id}/addresses/#{secondary['id']}/resend", as: :json, headers: SAME_ORIGIN
    assert_response :success

    patch "#{URL}/#{e.id}/addresses/#{secondary['id']}/primary", as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "not_confirmed", response.parsed_body.dig("error", "code")
    assert_equal "ines@exemple.org", e.member.reload.email

    MemberEmail.find(secondary["id"]).confirm!
    patch "#{URL}/#{e.id}/addresses/#{secondary['id']}/primary", as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "ines.bis@exemple.org", response.parsed_body.dig("member", "addresses", "main")

    former = e.member.reload.secondary_emails.sole
    delete "#{URL}/#{e.id}/addresses/#{former.id}", as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_empty response.parsed_body.dig("member", "addresses", "secondary")
  end

  # #98 (sécurité) — ajouter une adresse à quelqu'un qui a un compte, c'est
  # pouvoir s'y connecter à sa place (mot de passe oublié, « Rendre principale »).
  test "les adresses : un non-admin du hub n'y touche pas (403)" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    e = member("jade@exemple.org", name: "Jade Exemple")
    address = e.member.secondary_emails.create!(email: "jade.bis@exemple.org", confirmed_at: Time.current)
    post "#{URL}/#{e.id}/addresses", params: { email: "intrus@exemple.org" }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
    patch "#{URL}/#{e.id}/addresses/#{address.id}/primary", as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
    delete "#{URL}/#{e.id}/addresses/#{address.id}", as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
    post "#{URL}/#{e.id}/addresses/#{address.id}/resend", as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal [ "jade.bis@exemple.org" ], e.member.reload.secondary_emails.map(&:email)
    get "#{URL}/#{e.id}"
    assert_equal "admins_seulement", response.parsed_body.dig("member", "addresses", "refusal", "code")
  end

  test "les adresses : même un admin du hub ne touche pas celles d'une personne qui a un compte, admin d'un autre hub compris" do
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    target = users(:two)
    Membership.find_or_create_by!(user: target, hub: hubs(:catalunya)).update!(role: "admin")
    e = @hub.member_enrollments.find_by(member: target.member) ||
        @hub.member_enrollments.create!(member: target.member, membership_type: "adherent", joined_on: Date.current, status: "active")
    address = target.member.secondary_emails.create!(email: "two.bis@exemple.org", confirmed_at: Time.current)
    before = target.email_address

    post "#{URL}/#{e.id}/addresses", params: { email: "intrus@exemple.org" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "compte_gere_par_la_personne", response.parsed_body.dig("error", "code")
    assert_match(/Mon compte/, response.parsed_body.dig("error", "messages", 0))
    patch "#{URL}/#{e.id}/addresses/#{address.id}/primary", as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    delete "#{URL}/#{e.id}/addresses/#{address.id}", as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    post "#{URL}/#{e.id}/addresses/#{address.id}/resend", as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content

    assert_equal before, target.reload.email_address
    assert_equal [ "two.bis@exemple.org" ], target.member.reload.secondary_emails.map(&:email)
    get "#{URL}/#{e.id}"
    assert_equal "compte_gere_par_la_personne", response.parsed_body.dig("member", "addresses", "refusal", "code")
  end

  # ── Ce que montrait la page v1 `administratio/members` (redirigée vers cet écran) ──

  def list(params = {})
    get URL, params: params
    assert_response :success
    response.parsed_body["administration_members"]
  end

  test "la liste ne porte que les adhésions du hub, sans pagination, et le filtre de cotisation lit current et none" do
    in_order = member("paye@exemple.org", name: "Bo Payé")
    in_order.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current + 1.year, amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    without = member("sans@exemple.org", name: "Sans Cotisation")
    elsewhere = member("ailleurs@exemple.org", name: "Ailleurs Exemple", hub: hubs(:catalunya))

    all = list
    assert_equal @hub.member_enrollments.count, all["total"]
    assert_equal all["total"], all["rows"].size, "plus de pagination : tous les membres"
    assert_nil row(all, elsewhere.id), "jamais l'adhésion d'un autre hub"

    current = list(fee_status: "current")
    assert_equal "current", current.dig("filters", "fee_status")
    assert row(current, in_order.id)
    assert_nil row(current, without.id)
    assert(current["rows"].all? { _1.dig("fee", "key") == "current" })
    assert_match(/\AEn ordre jusqu'au /, row(current, in_order.id).dig("fee", "label"))

    no = list(fee_status: "none")
    assert row(no, without.id)
    assert_nil row(no, in_order.id)

    # Les compteurs des pastilles portent sur tout le hub, jamais sur le filtre.
    assert_equal @hub.member_enrollments.group(:membership_type).count, current.dig("counts", "types")
  end

  test "le suivi de la cotisation : créée mais non envoyée = « À régler » sans demande ; envoyée = datée ; rappel daté" do
    waiting = member("attente@exemple.org", name: "At Tente", amount: 20_00) # requested_at nil : rien n'est parti
    sent = member("envoye@exemple.org", name: "En Voyé", amount: 20_00)
    sent.membership_fees.sole.update!(requested_at: Time.zone.local(2026, 7, 18, 10), reminded_at: Time.zone.local(2026, 8, 2, 9))
    offered = member("offert@exemple.org", name: "Of Fert")
    offered.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31), amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)

    body = list
    a = row(body, waiting.id)["fee"]
    assert_equal [ "pending", "À régler", nil, nil, nil ], a.values_at("key", "label", "requested_on", "paid_on", "reminder_on")
    e = row(body, sent.id)["fee"]
    assert_equal [ "2026-07-18", "2026-08-02" ], e.values_at("requested_on", "reminder_on")
    assert_equal "offered", row(body, offered.id).dig("fee", "key")
    assert_nil row(body, offered.id)["fee_due"]
  end

  test "la fiche propose « Marquer payée » et le rappel seulement s'il y a une cotisation à régler ; un rappel déjà parti est daté" do
    without = member_enrollments(:one_wallonie)
    get "#{URL}/#{without.id}"
    assert_nil response.parsed_body.dig("member", "to_settle"), "rien à régler : ni « Marquer payée » ni rappel"

    e = member("rappel@exemple.org", name: "Ra Ppel", amount: 20_00)
    e.membership_fees.sole.update!(requested_at: 1.month.ago)
    get "#{URL}/#{e.id}"
    r = response.parsed_body.dig("member", "to_settle")
    assert_equal [ 20_00, true, nil ], r.values_at("amount_cents", "possible_reminder", "reminder_on")

    post "#{ACTIONS}/#{e.id}/send_fee_reminder", params: { fee_status: "pending" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal Date.current.iso8601, list(fee_status: "pending").then { |c| row(c, e.id).dig("fee", "reminder_on") }
    get "#{URL}/#{e.id}"
    assert_equal Date.current.iso8601, response.parsed_body.dig("member", "to_settle", "reminder_on"), "la confirmation du second rappel dira qu'un rappel est déjà parti"
  end

  test "un membre qui a des adresses confirmées le dit dans la liste ; une non confirmée ne compte pas" do
    e = member("multi@exemple.org", name: "Mu Lti")
    e.member.secondary_emails.create!(email: "multi.bis@exemple.org", confirmed_at: Time.current)
    e.member.secondary_emails.create!(email: "multi.ter@exemple.org")
    assert_equal 1, row(list, e.id)["other_addresses"]
  end

  test "la structure de la barre filtre les adhésions, et l'écran ne fait de cet exercice aucun filtre" do
    ygg = structures(:yggdrasil)
    asbl = structures(:semisto_asbl)
    one = member_enrollments(:one_wallonie)
    two = member_enrollments(:two_wallonie)
    one.update!(structure: ygg)
    two.update!(structure: asbl)

    body = list(structure_id: ygg.id)
    assert row(body, one.id)
    assert_nil row(body, two.id)
    assert_equal ygg.id, body.dig("context", "structure", "id")
    assert_operator list(structure_id: structures(:catalunya_default).id)["total"], :==, @hub.member_enrollments.count,
                    "la structure d'un autre hub ne filtre rien"
    # Un exercice passé ne filtre pas les adhésions (elles n'ont pas de date de pièce).
    assert_equal list["total"], list(fiscal_year: 2019)["total"]
  end

  test "les demandes « devenir effectif » en attente se lisent pour tout membre du hub, sans celles d'un autre hub" do
    membership = member("demande@exemple.org", name: "De Mande")
    d = FullMemberRequest.create!(hub: @hub, member_enrollment: membership, status: "pending", motivation: "Je m'engage")
    elsewhere = member("demande.ailleurs@exemple.org", name: "Ailleurs Demande", hub: hubs(:catalunya))
    other = FullMemberRequest.create!(hub: hubs(:catalunya), member_enrollment: elsewhere, status: "pending")
    request_row = list["requests"].find { _1["id"] == d.id }
    assert_equal [ "De Mande", "Je m'engage", Date.current.iso8601 ], request_row.values_at("name", "motivation", "requested_on")
    assert_not_includes list["requests"].map { _1["id"] }, other.id
  end

  test "isolation : l'adhésion ou l'adresse d'un autre hub est introuvable" do
    elsewhere = member("jules@exemple.org", name: "Jules Exemple", hub: hubs(:catalunya))
    other = member("karim@exemple.org", name: "Karim Exemple", hub: hubs(:catalunya))
    address = other.member.secondary_emails.create!(email: "karim.bis@exemple.org")
    here = member("lea@exemple.org", name: "Léa Exemple")
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")

    get URL
    assert_nil row(response.parsed_body["administration_members"], elsewhere.id)
    get "#{URL}/#{elsewhere.id}"
    assert_response :not_found
    patch "#{URL}/#{elsewhere.id}/field", params: { field: "address", value: "Ici" }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    delete "#{URL}/#{here.id}/addresses/#{address.id}", as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    assert MemberEmail.exists?(address.id)
  end
end
