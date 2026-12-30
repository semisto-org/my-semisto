require "test_helper"

# v2 : les Membres de l'ASBL en React. La liste (`/api/v1/my/administration/members`,
# filtres type et cotisation de la v1, cotisations à régler en pied), la fiche du
# tiroir (`…/membres/:id`), la cellule (date d'adhésion, domicile) et les
# adresses e-mail ; les gestes de la fiche passent par l'API existante
# `/administratio/members/:id/…`. Le registre des membres est un registre légal :
# un changement de type AJOUTE une ligne datée, il ne réécrit jamais l'histoire.
class ApiMyAdministratifMembresTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/members".freeze
  GESTES = "/api/v1/administratio/members".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def membre(email, nom:, montant: nil, type: "adherent", hub: @hub)
    enrollment = MemberEnrollment.create!(member: Member.create!(email: email, name: nom, locale: "fr"),
                                          hub: hub, status: "active", joined_on: Date.new(2026, 3, 1), membership_type: type)
    if montant
      enrollment.membership_fees.create!(hub: hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                         amount_cents: montant, source: "paid_online", status: "pending")
    end
    enrollment
  end

  def ligne(body, id) = body["lignes"].find { _1["id"] == id }

  test "sans le grant administratio : 403" do
    e = membre("zoe@exemple.org", nom: "Zoé Exemple")
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{e.id}"
    assert_response :forbidden
    patch "#{URL}/#{e.id}/field", params: { field: "address", value: "Rue Exemple 1" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
  end

  test "la liste : triée par nom, filtres de la v1, cotisations à régler en pied, barre vers la v2" do
    anna = membre("anna@exemple.org", nom: "Anna Exemple", montant: 20_00)
    bruno = membre("bruno@exemple.org", nom: "bruno Exemple", montant: 35_00, type: "effectif")
    get URL
    assert_response :success
    body = response.parsed_body["administratif_membres"]
    assert_equal @hub.member_enrollments.count, body["total"]
    names = body["lignes"].map { _1["member"] }
    assert_equal names.sort_by(&:downcase), names
    assert_equal body["lignes"].sum { _1["fee_due"].to_i }, body.dig("totaux", "fee_due")
    assert_operator body.dig("totaux", "fee_due"), :>=, 55_00
    a = ligne(body, anna.id)
    assert_equal({ "cle" => "pending", "libelle" => "À régler" }, a["fee"].slice("cle", "libelle"))
    assert_equal 20_00, a["fee_due"]
    assert_equal "2026-03-01", a["joined_on"]
    assert_equal "members", body.dig("colonnes", "table")
    assert_includes body.dig("colonnes", "requises"), "member"
    entry = body.dig("barre", "groupes").flat_map { _1["entrees"] }.find { _1["cle"] == "members" }
    assert_match %r{\A/app/administration/members\?}, entry["url"]
    assert_equal({ "promouvoir" => "/app/administration/members/promote", "bareme" => "/app/administration/members/fee-scale" }, body["liens"].slice("promouvoir", "bareme"))
    assert_equal %w[nouveau promouvoir bareme], body["liens"].keys

    get URL, params: { membership_type: "effectif" }
    body = response.parsed_body["administratif_membres"]
    assert_equal "effectif", body.dig("filtres", "membership_type")
    assert(body["lignes"].all? { _1.dig("type", "cle") == "effectif" })
    assert ligne(body, bruno.id)

    get URL, params: { fee_status: "pending", membership_type: "inconnu" }
    body = response.parsed_body["administratif_membres"]
    assert_nil body.dig("filtres", "membership_type"), "un type inconnu est ignoré"
    assert(body["lignes"].all? { _1.dig("fee", "cle") == "pending" })
    assert ligne(body, anna.id)
  end

  test "la cellule : date d'adhésion et domicile, avec les refus de la v1" do
    e = membre("emile@exemple.org", nom: "Émile Exemple")
    patch "#{URL}/#{e.id}/field", params: { field: "joined_on", value: "2025-09-20" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "2025-09-20", response.parsed_body.dig("ligne", "joined_on")
    assert_equal Date.new(2025, 9, 20), e.reload.joined_on

    patch "#{URL}/#{e.id}/field", params: { field: "joined_on", value: "20/09/2025" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "joined_on", response.parsed_body.dig("error", "field")
    assert_match(/\AMembre depuis : /, response.parsed_body.dig("error", "messages", 0))

    patch "#{URL}/#{e.id}/field", params: { field: "address", value: "  Rue des Sources 4, 5530 Yvoir " }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "Rue des Sources 4, 5530 Yvoir", e.member.reload.address

    e.member.update!(address: "Rue Exemple 1\n5000 Namur")
    patch "#{URL}/#{e.id}/field", params: { field: "address", value: "Ailleurs" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "Rue Exemple 1\n5000 Namur", e.member.reload.address, "un domicile sur plusieurs lignes se corrige dans le registre"

    patch "#{URL}/#{e.id}/field", params: { field: "membership_type", value: "effectif" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "adherent", e.reload.membership_type, "le type change par un geste daté, jamais en cellule"
  end

  test "la fiche : le changement de type AJOUTE une ligne datée au journal, sans réécrire l'histoire" do
    e = membre("fanny@exemple.org", nom: "Fanny Exemple")
    patch "#{GESTES}/#{e.id}/change_type", params: { membership_type: "effectif", effective_on: "2026-10-01" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    patch "#{GESTES}/#{e.id}/change_type", params: { membership_type: "adherent", effective_on: "2026-11-15" }, as: :json, headers: MEME_ORIGINE
    assert_response :success

    get "#{URL}/#{e.id}"
    assert_response :success
    record = response.parsed_body["membre"]
    assert_equal "Fanny Exemple", record["nom"]
    assert_equal "adherent", record.dig("type", "cle")
    assert_equal [ %w[Adhérent 2026-03-01], %w[Effectif 2026-10-01], %w[Adhérent 2026-11-15] ],
                 record["journal_types"].map { [ _1["type"], _1["effective_on"] ] }
    assert_equal "effectif", e.reload.membership_type_on(Date.new(2026, 10, 31)), "le type à une date passée se relit tel quel"
  end

  test "la cotisation : marquée payée à la date saisie, rappel un par un" do
    e = membre("gaston@exemple.org", nom: "Gaston Exemple", montant: 20_00)
    get "#{URL}/#{e.id}"
    to_settle = response.parsed_body.dig("membre", "a_regler")
    assert_equal 20_00, to_settle["montant_cents"]
    assert to_settle["rappel_possible"]
    assert_nil to_settle["rappel_le"]

    assert_enqueued_email_with MembershipMailer, :reminder, args: [ e.membership_fees.sole ] do
      post "#{GESTES}/#{e.id}/send_fee_reminder", as: :json, headers: MEME_ORIGINE
    end
    assert_response :success
    get "#{URL}/#{e.id}"
    assert_equal Date.current.iso8601, response.parsed_body.dig("membre", "a_regler", "rappel_le")

    # Une date qui n'est pas AAAA-MM-JJ est refusée, pas devinée (« 3 » n'est pas le 3 du mois).
    patch "#{GESTES}/#{e.id}/mark_fee_paid", params: { paid_on: "3" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "pending", e.membership_fees.sole.reload.status
    patch "#{GESTES}/#{e.id}/mark_fee_paid", params: { paid_on: "2026-10-15" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    get "#{URL}/#{e.id}"
    record = response.parsed_body["membre"]
    assert_nil record["a_regler"]
    assert_equal "2026-10-15", record.dig("cotisations", 0, "payee_le")
    assert_equal "current", record.dig("cotisation", "cle")
  end

  test "le registre : domicile et sortie datée, la sortie exige une décision" do
    e = membre("hugo@exemple.org", nom: "Hugo Exemple")
    patch "#{GESTES}/#{e.id}/update_registry", params: { address: "Rue Exemple 2", left_on: "2026-11-30", leave_reason: "" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_nil e.reload.left_on
    assert_predicate e.member.reload.address, :blank?, "rien n'est écrit quand la sortie est refusée"

    patch "#{GESTES}/#{e.id}/update_registry", params: { address: "Rue Exemple 2", left_on: "2026-11-30", leave_reason: "demission" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    get "#{URL}/#{e.id}"
    register = response.parsed_body.dig("membre", "registre")
    assert_equal "Rue Exemple 2", register["address"]
    assert_equal "2026-11-30", register["left_on"]
    assert_equal "demission", register["leave_reason"]
    assert register["raison"].present?
  end

  test "les adresses e-mail d'un membre sans compte (admin du hub) : ajout à confirmer, renvoi, principale refusée tant que non confirmée, retrait" do
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    e = membre("ines@exemple.org", nom: "Inès Exemple")
    get "#{URL}/#{e.id}"
    assert_nil response.parsed_body.dig("membre", "adresses", "refus")
    post "#{URL}/#{e.id}/addresses", params: { email: "ines.bis@exemple.org" }, as: :json, headers: MEME_ORIGINE
    assert_response :created
    secondary = response.parsed_body.dig("membre", "adresses", "secondaires").sole
    assert_equal({ "email" => "ines.bis@exemple.org", "confirmee" => false }, secondary.slice("email", "confirmee"))

    post "#{URL}/#{e.id}/addresses", params: { email: "pas-une-adresse" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert response.parsed_body.dig("error", "champs", "email").present?

    post "#{URL}/#{e.id}/addresses/#{secondary['id']}/resend", as: :json, headers: MEME_ORIGINE
    assert_response :success

    patch "#{URL}/#{e.id}/addresses/#{secondary['id']}/primary", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "not_confirmed", response.parsed_body.dig("error", "code")
    assert_equal "ines@exemple.org", e.member.reload.email

    MemberEmail.find(secondary["id"]).confirm!
    patch "#{URL}/#{e.id}/addresses/#{secondary['id']}/primary", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "ines.bis@exemple.org", response.parsed_body.dig("membre", "adresses", "principale")

    former = e.member.reload.secondary_emails.sole
    delete "#{URL}/#{e.id}/addresses/#{former.id}", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_empty response.parsed_body.dig("membre", "adresses", "secondaires")
  end

  # #98 (sécurité) — ajouter une adresse à quelqu'un qui a un compte, c'est
  # pouvoir s'y connecter à sa place (mot de passe oublié, « Rendre principale »).
  test "les adresses : un non-admin du hub n'y touche pas (403)" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    e = membre("jade@exemple.org", nom: "Jade Exemple")
    address = e.member.secondary_emails.create!(email: "jade.bis@exemple.org", confirmed_at: Time.current)
    post "#{URL}/#{e.id}/addresses", params: { email: "intrus@exemple.org" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    patch "#{URL}/#{e.id}/addresses/#{address.id}/primary", as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    delete "#{URL}/#{e.id}/addresses/#{address.id}", as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    post "#{URL}/#{e.id}/addresses/#{address.id}/resend", as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal [ "jade.bis@exemple.org" ], e.member.reload.secondary_emails.map(&:email)
    get "#{URL}/#{e.id}"
    assert_equal "admins_seulement", response.parsed_body.dig("membre", "adresses", "refus", "code")
  end

  test "les adresses : même un admin du hub ne touche pas celles d'une personne qui a un compte, admin d'un autre hub compris" do
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    target = users(:two)
    Membership.find_or_create_by!(user: target, hub: hubs(:catalunya)).update!(role: "admin")
    e = @hub.member_enrollments.find_by(member: target.member) ||
        @hub.member_enrollments.create!(member: target.member, membership_type: "adherent", joined_on: Date.current, status: "active")
    address = target.member.secondary_emails.create!(email: "two.bis@exemple.org", confirmed_at: Time.current)
    before = target.email_address

    post "#{URL}/#{e.id}/addresses", params: { email: "intrus@exemple.org" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "compte_gere_par_la_personne", response.parsed_body.dig("error", "code")
    assert_match(/Mon compte/, response.parsed_body.dig("error", "messages", 0))
    patch "#{URL}/#{e.id}/addresses/#{address.id}/primary", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    delete "#{URL}/#{e.id}/addresses/#{address.id}", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    post "#{URL}/#{e.id}/addresses/#{address.id}/resend", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content

    assert_equal before, target.reload.email_address
    assert_equal [ "two.bis@exemple.org" ], target.member.reload.secondary_emails.map(&:email)
    get "#{URL}/#{e.id}"
    assert_equal "compte_gere_par_la_personne", response.parsed_body.dig("membre", "adresses", "refus", "code")
  end

  # ── Ce que montrait la page v1 `administratio/members` (redirigée vers cet écran) ──

  def liste(params = {})
    get URL, params: params
    assert_response :success
    response.parsed_body["administratif_membres"]
  end

  test "la liste ne porte que les adhésions du hub, sans pagination, et le filtre de cotisation lit current et none" do
    in_order = membre("paye@exemple.org", nom: "Bo Payé")
    in_order.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current + 1.year, amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    without = membre("sans@exemple.org", nom: "Sans Cotisation")
    elsewhere = membre("ailleurs@exemple.org", nom: "Ailleurs Exemple", hub: hubs(:catalunya))

    all = liste
    assert_equal @hub.member_enrollments.count, all["total"]
    assert_equal all["total"], all["lignes"].size, "plus de pagination : tous les membres"
    assert_nil ligne(all, elsewhere.id), "jamais l'adhésion d'un autre hub"

    current = liste(fee_status: "current")
    assert_equal "current", current.dig("filtres", "fee_status")
    assert ligne(current, in_order.id)
    assert_nil ligne(current, without.id)
    assert(current["lignes"].all? { _1.dig("fee", "cle") == "current" })
    assert_match(/\AEn ordre jusqu'au /, ligne(current, in_order.id).dig("fee", "libelle"))

    no = liste(fee_status: "none")
    assert ligne(no, without.id)
    assert_nil ligne(no, in_order.id)

    # Les compteurs des pastilles portent sur tout le hub, jamais sur le filtre.
    assert_equal @hub.member_enrollments.group(:membership_type).count, current.dig("compteurs", "types")
  end

  test "le suivi de la cotisation : créée mais non envoyée = « À régler » sans demande ; envoyée = datée ; rappel daté" do
    waiting = membre("attente@exemple.org", nom: "At Tente", montant: 20_00) # requested_at nil : rien n'est parti
    sent = membre("envoye@exemple.org", nom: "En Voyé", montant: 20_00)
    sent.membership_fees.sole.update!(requested_at: Time.zone.local(2026, 7, 18, 10), reminded_at: Time.zone.local(2026, 8, 2, 9))
    offered = membre("offert@exemple.org", nom: "Of Fert")
    offered.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31), amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)

    body = liste
    a = ligne(body, waiting.id)["fee"]
    assert_equal [ "pending", "À régler", nil, nil, nil ], a.values_at("cle", "libelle", "demande_le", "payee_le", "rappel_le")
    e = ligne(body, sent.id)["fee"]
    assert_equal [ "2026-07-18", "2026-08-02" ], e.values_at("demande_le", "rappel_le")
    assert_equal "offered", ligne(body, offered.id).dig("fee", "cle")
    assert_nil ligne(body, offered.id)["fee_due"]
  end

  test "la fiche propose « Marquer payée » et le rappel seulement s'il y a une cotisation à régler ; un rappel déjà parti est daté" do
    without = member_enrollments(:one_wallonie)
    get "#{URL}/#{without.id}"
    assert_nil response.parsed_body.dig("membre", "a_regler"), "rien à régler : ni « Marquer payée » ni rappel"

    e = membre("rappel@exemple.org", nom: "Ra Ppel", montant: 20_00)
    e.membership_fees.sole.update!(requested_at: 1.month.ago)
    get "#{URL}/#{e.id}"
    r = response.parsed_body.dig("membre", "a_regler")
    assert_equal [ 20_00, true, nil ], r.values_at("montant_cents", "rappel_possible", "rappel_le")

    post "#{GESTES}/#{e.id}/send_fee_reminder", params: { fee_status: "pending" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal Date.current.iso8601, liste(fee_status: "pending").then { |c| ligne(c, e.id).dig("fee", "rappel_le") }
    get "#{URL}/#{e.id}"
    assert_equal Date.current.iso8601, response.parsed_body.dig("membre", "a_regler", "rappel_le"), "la confirmation du second rappel dira qu'un rappel est déjà parti"
  end

  test "un membre qui a des adresses confirmées le dit dans la liste ; une non confirmée ne compte pas" do
    e = membre("multi@exemple.org", nom: "Mu Lti")
    e.member.secondary_emails.create!(email: "multi.bis@exemple.org", confirmed_at: Time.current)
    e.member.secondary_emails.create!(email: "multi.ter@exemple.org")
    assert_equal 1, ligne(liste, e.id)["autres_adresses"]
  end

  test "la structure de la barre filtre les adhésions, et l'écran ne fait de cet exercice aucun filtre" do
    ygg = structures(:yggdrasil)
    asbl = structures(:semisto_asbl)
    one = member_enrollments(:one_wallonie)
    two = member_enrollments(:two_wallonie)
    one.update!(structure: ygg)
    two.update!(structure: asbl)

    body = liste(structure_id: ygg.id)
    assert ligne(body, one.id)
    assert_nil ligne(body, two.id)
    assert_equal ygg.id, body.dig("contexte", "structure", "id")
    assert_operator liste(structure_id: structures(:catalunya_default).id)["total"], :==, @hub.member_enrollments.count,
                    "la structure d'un autre hub ne filtre rien"
    # Un exercice passé ne filtre pas les adhésions (elles n'ont pas de date de pièce).
    assert_equal liste["total"], liste(exercice: 2019)["total"]
  end

  test "les demandes « devenir effectif » en attente se lisent pour tout membre du hub, sans celles d'un autre hub" do
    membership = membre("demande@exemple.org", nom: "De Mande")
    d = EffectifRequest.create!(hub: @hub, member_enrollment: membership, status: "pending", motivation: "Je m'engage")
    elsewhere = membre("demande.ailleurs@exemple.org", nom: "Ailleurs Demande", hub: hubs(:catalunya))
    other = EffectifRequest.create!(hub: hubs(:catalunya), member_enrollment: elsewhere, status: "pending")
    request_row = liste["demandes"].find { _1["id"] == d.id }
    assert_equal [ "De Mande", "Je m'engage", Date.current.iso8601 ], request_row.values_at("nom", "motivation", "demandee_le")
    assert_not_includes liste["demandes"].map { _1["id"] }, other.id
  end

  test "isolation : l'adhésion ou l'adresse d'un autre hub est introuvable" do
    elsewhere = membre("jules@exemple.org", nom: "Jules Exemple", hub: hubs(:catalunya))
    other = membre("karim@exemple.org", nom: "Karim Exemple", hub: hubs(:catalunya))
    address = other.member.secondary_emails.create!(email: "karim.bis@exemple.org")
    here = membre("lea@exemple.org", nom: "Léa Exemple")
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")

    get URL
    assert_nil ligne(response.parsed_body["administratif_membres"], elsewhere.id)
    get "#{URL}/#{elsewhere.id}"
    assert_response :not_found
    patch "#{URL}/#{elsewhere.id}/field", params: { field: "address", value: "Ici" }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    delete "#{URL}/#{here.id}/addresses/#{address.id}", as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert MemberEmail.exists?(address.id)
  end
end
