require "test_helper"

# v2 : les Membres de l'ASBL en React. La liste (`/api/v1/my/administratif/membres`,
# filtres type et cotisation de la v1, cotisations à régler en pied), la fiche du
# tiroir (`…/membres/:id`), la cellule (date d'adhésion, domicile) et les
# adresses e-mail ; les gestes de la fiche passent par l'API existante
# `/administratio/members/:id/…`. Le registre des membres est un registre légal :
# un changement de type AJOUTE une ligne datée, il ne réécrit jamais l'histoire.
class ApiMyAdministratifMembresTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administratif/membres".freeze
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

  def ligne(corps, id) = corps["lignes"].find { _1["id"] == id }

  test "sans le grant administratio : 403" do
    e = membre("zoe@exemple.org", nom: "Zoé Exemple")
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{e.id}"
    assert_response :forbidden
    patch "#{URL}/#{e.id}/champ", params: { field: "address", value: "Rue Exemple 1" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
  end

  test "la liste : triée par nom, filtres de la v1, cotisations à régler en pied, barre vers la v2" do
    anna = membre("anna@exemple.org", nom: "Anna Exemple", montant: 20_00)
    bruno = membre("bruno@exemple.org", nom: "bruno Exemple", montant: 35_00, type: "effectif")
    get URL
    assert_response :success
    corps = response.parsed_body["administratif_membres"]
    assert_equal @hub.member_enrollments.count, corps["total"]
    noms = corps["lignes"].map { _1["member"] }
    assert_equal noms.sort_by(&:downcase), noms
    assert_equal corps["lignes"].sum { _1["fee_due"].to_i }, corps.dig("totaux", "fee_due")
    assert_operator corps.dig("totaux", "fee_due"), :>=, 55_00
    a = ligne(corps, anna.id)
    assert_equal({ "cle" => "pending", "libelle" => "À régler" }, a["fee"].slice("cle", "libelle"))
    assert_equal 20_00, a["fee_due"]
    assert_equal "2026-03-01", a["joined_on"]
    assert_equal "members", corps.dig("colonnes", "table")
    assert_includes corps.dig("colonnes", "requises"), "member"
    entree = corps.dig("barre", "groupes").flat_map { _1["entrees"] }.find { _1["cle"] == "members" }
    assert_match %r{\A/app/administration/members\?}, entree["url"]
    assert_equal({ "promouvoir" => "/app/administration/members/promote", "bareme" => "/app/administration/members/fee-scale" }, corps["liens"].slice("promouvoir", "bareme"))
    assert_equal %w[nouveau promouvoir bareme], corps["liens"].keys

    get URL, params: { membership_type: "effectif" }
    corps = response.parsed_body["administratif_membres"]
    assert_equal "effectif", corps.dig("filtres", "membership_type")
    assert(corps["lignes"].all? { _1.dig("type", "cle") == "effectif" })
    assert ligne(corps, bruno.id)

    get URL, params: { fee_status: "pending", membership_type: "inconnu" }
    corps = response.parsed_body["administratif_membres"]
    assert_nil corps.dig("filtres", "membership_type"), "un type inconnu est ignoré"
    assert(corps["lignes"].all? { _1.dig("fee", "cle") == "pending" })
    assert ligne(corps, anna.id)
  end

  test "la cellule : date d'adhésion et domicile, avec les refus de la v1" do
    e = membre("emile@exemple.org", nom: "Émile Exemple")
    patch "#{URL}/#{e.id}/champ", params: { field: "joined_on", value: "2025-09-20" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "2025-09-20", response.parsed_body.dig("ligne", "joined_on")
    assert_equal Date.new(2025, 9, 20), e.reload.joined_on

    patch "#{URL}/#{e.id}/champ", params: { field: "joined_on", value: "20/09/2025" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "joined_on", response.parsed_body.dig("error", "field")
    assert_match(/\AMembre depuis : /, response.parsed_body.dig("error", "messages", 0))

    patch "#{URL}/#{e.id}/champ", params: { field: "address", value: "  Rue des Sources 4, 5530 Yvoir " }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "Rue des Sources 4, 5530 Yvoir", e.member.reload.address

    e.member.update!(address: "Rue Exemple 1\n5000 Namur")
    patch "#{URL}/#{e.id}/champ", params: { field: "address", value: "Ailleurs" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "Rue Exemple 1\n5000 Namur", e.member.reload.address, "un domicile sur plusieurs lignes se corrige dans le registre"

    patch "#{URL}/#{e.id}/champ", params: { field: "membership_type", value: "effectif" }, as: :json, headers: MEME_ORIGINE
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
    fiche = response.parsed_body["membre"]
    assert_equal "Fanny Exemple", fiche["nom"]
    assert_equal "adherent", fiche.dig("type", "cle")
    assert_equal [ %w[Adhérent 2026-03-01], %w[Effectif 2026-10-01], %w[Adhérent 2026-11-15] ],
                 fiche["journal_types"].map { [ _1["type"], _1["effective_on"] ] }
    assert_equal "effectif", e.reload.membership_type_on(Date.new(2026, 10, 31)), "le type à une date passée se relit tel quel"
  end

  test "la cotisation : marquée payée à la date saisie, rappel un par un" do
    e = membre("gaston@exemple.org", nom: "Gaston Exemple", montant: 20_00)
    get "#{URL}/#{e.id}"
    a_regler = response.parsed_body.dig("membre", "a_regler")
    assert_equal 20_00, a_regler["montant_cents"]
    assert a_regler["rappel_possible"]
    assert_nil a_regler["rappel_le"]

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
    fiche = response.parsed_body["membre"]
    assert_nil fiche["a_regler"]
    assert_equal "2026-10-15", fiche.dig("cotisations", 0, "payee_le")
    assert_equal "current", fiche.dig("cotisation", "cle")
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
    registre = response.parsed_body.dig("membre", "registre")
    assert_equal "Rue Exemple 2", registre["address"]
    assert_equal "2026-11-30", registre["left_on"]
    assert_equal "demission", registre["leave_reason"]
    assert registre["raison"].present?
  end

  test "les adresses e-mail d'un membre sans compte (admin du hub) : ajout à confirmer, renvoi, principale refusée tant que non confirmée, retrait" do
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    e = membre("ines@exemple.org", nom: "Inès Exemple")
    get "#{URL}/#{e.id}"
    assert_nil response.parsed_body.dig("membre", "adresses", "refus")
    post "#{URL}/#{e.id}/adresses", params: { email: "ines.bis@exemple.org" }, as: :json, headers: MEME_ORIGINE
    assert_response :created
    secondaire = response.parsed_body.dig("membre", "adresses", "secondaires").sole
    assert_equal({ "email" => "ines.bis@exemple.org", "confirmee" => false }, secondaire.slice("email", "confirmee"))

    post "#{URL}/#{e.id}/adresses", params: { email: "pas-une-adresse" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert response.parsed_body.dig("error", "champs", "email").present?

    post "#{URL}/#{e.id}/adresses/#{secondaire['id']}/renvoyer", as: :json, headers: MEME_ORIGINE
    assert_response :success

    patch "#{URL}/#{e.id}/adresses/#{secondaire['id']}/principale", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "not_confirmed", response.parsed_body.dig("error", "code")
    assert_equal "ines@exemple.org", e.member.reload.email

    MemberEmail.find(secondaire["id"]).confirm!
    patch "#{URL}/#{e.id}/adresses/#{secondaire['id']}/principale", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "ines.bis@exemple.org", response.parsed_body.dig("membre", "adresses", "principale")

    ancienne = e.member.reload.secondary_emails.sole
    delete "#{URL}/#{e.id}/adresses/#{ancienne.id}", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_empty response.parsed_body.dig("membre", "adresses", "secondaires")
  end

  # #98 (sécurité) — ajouter une adresse à quelqu'un qui a un compte, c'est
  # pouvoir s'y connecter à sa place (mot de passe oublié, « Rendre principale »).
  test "les adresses : un non-admin du hub n'y touche pas (403)" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    e = membre("jade@exemple.org", nom: "Jade Exemple")
    adresse = e.member.secondary_emails.create!(email: "jade.bis@exemple.org", confirmed_at: Time.current)
    post "#{URL}/#{e.id}/adresses", params: { email: "intrus@exemple.org" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    patch "#{URL}/#{e.id}/adresses/#{adresse.id}/principale", as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    delete "#{URL}/#{e.id}/adresses/#{adresse.id}", as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    post "#{URL}/#{e.id}/adresses/#{adresse.id}/renvoyer", as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal [ "jade.bis@exemple.org" ], e.member.reload.secondary_emails.map(&:email)
    get "#{URL}/#{e.id}"
    assert_equal "admins_seulement", response.parsed_body.dig("membre", "adresses", "refus", "code")
  end

  test "les adresses : même un admin du hub ne touche pas celles d'une personne qui a un compte, admin d'un autre hub compris" do
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    cible = users(:two)
    Membership.find_or_create_by!(user: cible, hub: hubs(:catalunya)).update!(role: "admin")
    e = @hub.member_enrollments.find_by(member: cible.member) ||
        @hub.member_enrollments.create!(member: cible.member, membership_type: "adherent", joined_on: Date.current, status: "active")
    adresse = cible.member.secondary_emails.create!(email: "two.bis@exemple.org", confirmed_at: Time.current)
    avant = cible.email_address

    post "#{URL}/#{e.id}/adresses", params: { email: "intrus@exemple.org" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "compte_gere_par_la_personne", response.parsed_body.dig("error", "code")
    assert_match(/Mon compte/, response.parsed_body.dig("error", "messages", 0))
    patch "#{URL}/#{e.id}/adresses/#{adresse.id}/principale", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    delete "#{URL}/#{e.id}/adresses/#{adresse.id}", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    post "#{URL}/#{e.id}/adresses/#{adresse.id}/renvoyer", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content

    assert_equal avant, cible.reload.email_address
    assert_equal [ "two.bis@exemple.org" ], cible.member.reload.secondary_emails.map(&:email)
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
    en_ordre = membre("paye@exemple.org", nom: "Bo Payé")
    en_ordre.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current + 1.year, amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    sans = membre("sans@exemple.org", nom: "Sans Cotisation")
    ailleurs = membre("ailleurs@exemple.org", nom: "Ailleurs Exemple", hub: hubs(:catalunya))

    tout = liste
    assert_equal @hub.member_enrollments.count, tout["total"]
    assert_equal tout["total"], tout["lignes"].size, "plus de pagination : tous les membres"
    assert_nil ligne(tout, ailleurs.id), "jamais l'adhésion d'un autre hub"

    courant = liste(fee_status: "current")
    assert_equal "current", courant.dig("filtres", "fee_status")
    assert ligne(courant, en_ordre.id)
    assert_nil ligne(courant, sans.id)
    assert(courant["lignes"].all? { _1.dig("fee", "cle") == "current" })
    assert_match(/\AEn ordre jusqu'au /, ligne(courant, en_ordre.id).dig("fee", "libelle"))

    aucune = liste(fee_status: "none")
    assert ligne(aucune, sans.id)
    assert_nil ligne(aucune, en_ordre.id)

    # Les compteurs des pastilles portent sur tout le hub, jamais sur le filtre.
    assert_equal @hub.member_enrollments.group(:membership_type).count, courant.dig("compteurs", "types")
  end

  test "le suivi de la cotisation : créée mais non envoyée = « À régler » sans demande ; envoyée = datée ; rappel daté" do
    attente = membre("attente@exemple.org", nom: "At Tente", montant: 20_00) # requested_at nil : rien n'est parti
    envoye = membre("envoye@exemple.org", nom: "En Voyé", montant: 20_00)
    envoye.membership_fees.sole.update!(requested_at: Time.zone.local(2026, 7, 18, 10), reminded_at: Time.zone.local(2026, 8, 2, 9))
    offert = membre("offert@exemple.org", nom: "Of Fert")
    offert.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31), amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)

    corps = liste
    a = ligne(corps, attente.id)["fee"]
    assert_equal [ "pending", "À régler", nil, nil, nil ], a.values_at("cle", "libelle", "demande_le", "payee_le", "rappel_le")
    e = ligne(corps, envoye.id)["fee"]
    assert_equal [ "2026-07-18", "2026-08-02" ], e.values_at("demande_le", "rappel_le")
    assert_equal "offered", ligne(corps, offert.id).dig("fee", "cle")
    assert_nil ligne(corps, offert.id)["fee_due"]
  end

  test "la fiche propose « Marquer payée » et le rappel seulement s'il y a une cotisation à régler ; un rappel déjà parti est daté" do
    sans = member_enrollments(:one_wallonie)
    get "#{URL}/#{sans.id}"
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
    un = member_enrollments(:one_wallonie)
    deux = member_enrollments(:two_wallonie)
    un.update!(structure: ygg)
    deux.update!(structure: asbl)

    corps = liste(structure_id: ygg.id)
    assert ligne(corps, un.id)
    assert_nil ligne(corps, deux.id)
    assert_equal ygg.id, corps.dig("contexte", "structure", "id")
    assert_operator liste(structure_id: structures(:catalunya_default).id)["total"], :==, @hub.member_enrollments.count,
                    "la structure d'un autre hub ne filtre rien"
    # Un exercice passé ne filtre pas les adhésions (elles n'ont pas de date de pièce).
    assert_equal liste["total"], liste(exercice: 2019)["total"]
  end

  test "les demandes « devenir effectif » en attente se lisent pour tout membre du hub, sans celles d'un autre hub" do
    adhesion = membre("demande@exemple.org", nom: "De Mande")
    d = EffectifRequest.create!(hub: @hub, member_enrollment: adhesion, status: "pending", motivation: "Je m'engage")
    ailleurs = membre("demande.ailleurs@exemple.org", nom: "Ailleurs Demande", hub: hubs(:catalunya))
    autre = EffectifRequest.create!(hub: hubs(:catalunya), member_enrollment: ailleurs, status: "pending")
    ligne_demande = liste["demandes"].find { _1["id"] == d.id }
    assert_equal [ "De Mande", "Je m'engage", Date.current.iso8601 ], ligne_demande.values_at("nom", "motivation", "demandee_le")
    assert_not_includes liste["demandes"].map { _1["id"] }, autre.id
  end

  test "isolation : l'adhésion ou l'adresse d'un autre hub est introuvable" do
    ailleurs = membre("jules@exemple.org", nom: "Jules Exemple", hub: hubs(:catalunya))
    autre = membre("karim@exemple.org", nom: "Karim Exemple", hub: hubs(:catalunya))
    adresse = autre.member.secondary_emails.create!(email: "karim.bis@exemple.org")
    ici = membre("lea@exemple.org", nom: "Léa Exemple")
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")

    get URL
    assert_nil ligne(response.parsed_body["administratif_membres"], ailleurs.id)
    get "#{URL}/#{ailleurs.id}"
    assert_response :not_found
    patch "#{URL}/#{ailleurs.id}/champ", params: { field: "address", value: "Ici" }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    delete "#{URL}/#{ici.id}/adresses/#{adresse.id}", as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert MemberEmail.exists?(adresse.id)
  end
end
