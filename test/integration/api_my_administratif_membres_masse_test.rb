require "test_helper"

# v2 (A17) : les gestes de masse des Membres. Les demandes « devenir effectif »
# et les envois groupés sur la liste, la promotion de contacts et le barème des
# cotisations. Ces gestes écrivent à des dizaines de personnes au nom de l'ASBL
# (ou fixent ce que tous paieront) : réservés aux admins du hub, en v2 comme en
# v1 ; la lecture suit la v1 (la lentille), sauf les adresses des contacts.
class ApiMyAdministratifMembresMasseTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  LISTE = "/api/v1/my/administration/members".freeze
  GESTES = "/api/v1/administratio/members".freeze
  BAREME = "/api/v1/administratio/membership_fee_rates".freeze
  DEMANDES = "/api/v1/administratio/full-member-requests".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @autre = hubs(:catalunya)
  end

  def entrer(user)
    sign_in_as user
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: user, interface: "administratio", hub: @hub)
  end

  def admin! = entrer(users(:one))
  def membre_simple! = entrer(users(:two))

  def adhesion(email, hub: @hub, offerte: false)
    e = MemberEnrollment.create!(member: Member.create!(email: email, name: email.split("@").first.capitalize, locale: "fr"),
                                 hub: hub, status: "active", joined_on: Date.new(2026, 1, 1), membership_type: "adherent")
    if offerte
      e.membership_fees.create!(hub: hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)
    end
    e
  end

  def demande(hub: @hub, motivation: nil)
    EffectifRequest.create!(hub: hub, member_enrollment: adhesion("demande#{SecureRandom.hex(3)}@exemple.org", hub: hub),
                            status: "pending", motivation: motivation)
  end

  def tarif(debut, hub: @hub, montant: 20_00)
    MembershipFeeRate.create!(hub: hub, membership_type: "adherent", amount_cents: montant, valid_from: debut)
  end

  test "un membre non admin lit les demandes et le barème, mais aucun geste de masse ne passe" do
    membre_simple!
    d = demande(motivation: "Je m'engage")
    adhesion("offerte@exemple.org", offerte: true)
    commence = tarif(Date.new(2026, 1, 1))
    futur = tarif(Date.new(2099, 1, 1))
    tarif(Date.new(2099, 1, 1), hub: @autre, montant: 99_00)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")

    get LISTE
    corps = response.parsed_body["administratif_membres"]
    assert_equal false, corps["admin"]
    assert_nil corps["envois"], "les comptes des envois ne servent qu'à qui peut envoyer"
    assert_equal "Je m'engage", corps["demandes"].find { _1["id"] == d.id }["motivation"]

    get "#{LISTE}/contacts"
    assert_response :success
    corps = response.parsed_body["administratif_promotion"]
    assert_equal false, corps["admin"]
    assert_nil corps["contacts"], "les adresses des contacts ne sortent pas pour qui ne peut pas promouvoir"
    assert corps["barre"]

    get "#{LISTE}/fee-scale"
    corps = response.parsed_body["administratif_bareme"]
    assert_equal false, corps["admin"]
    assert_equal [ futur.id, commence.id ], corps["lignes"].map { _1["id"] }, "le barème du hub seul, jamais celui d'un autre hub"

    assert_no_emails do
      assert_no_changes -> { [ MemberEnrollment.count, MembershipFeeRate.count, d.reload.status ] } do
        post "#{GESTES}/promote_contacts", params: { contact_ids: [ contact.id ], send_welcome: true }, as: :json, headers: MEME_ORIGINE
        assert_response :forbidden
        %w[fee_campaign conversion_value_emails conversion_invitations].each do |envoi|
          post "#{GESTES}/#{envoi}", as: :json, headers: MEME_ORIGINE
          assert_response :forbidden, envoi
        end
        post BAREME, params: { membership_type: "adherent", valid_from: "2099-06-01", amount_euros: "30" }, as: :json, headers: MEME_ORIGINE
        assert_response :forbidden
        delete "#{BAREME}/#{futur.id}", as: :json, headers: MEME_ORIGINE
        assert_response :forbidden
        patch "#{DEMANDES}/#{d.id}/accept", params: { effective_on: "2026-06-15" }, as: :json, headers: MEME_ORIGINE
        assert_response :forbidden
        patch "#{DEMANDES}/#{d.id}/decline", as: :json, headers: MEME_ORIGINE
        assert_response :forbidden
      end
    end
  end

  test "un admin voit les demandes du hub seul, la prochaine AG et ce que chaque envoi toucherait" do
    admin!
    d = demande(motivation: "Je m'engage")
    ailleurs = demande(hub: @autre)
    adhesion("offerte@exemple.org", offerte: true)
    GeneralAssembly.create!(hub: @hub, held_on: Date.current + 30, title: "AG")

    get LISTE
    corps = response.parsed_body["administratif_membres"]
    assert_equal true, corps["admin"]
    ids = corps["demandes"].map { _1["id"] }
    assert_includes ids, d.id
    assert_not_includes ids, ailleurs.id
    assert_equal Date.current.iso8601, corps["demandes"].find { _1["id"] == d.id }["demandee_le"]
    assert_equal (Date.current + 30).iso8601, corps["prochaine_ag"]
    envois = corps["envois"]
    assert_equal "2026-12-31", envois.dig("campagne", "jusqu_au")
    assert_operator envois["valeur"], :>=, 1
    assert_equal 0, envois["invitation"]
  end

  test "les envois groupés d'un admin : idempotents, une relance n'envoie rien deux fois" do
    admin!
    adhesion("offerte@exemple.org", offerte: true)
    post "#{GESTES}/conversion_value_emails", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_operator response.parsed_body["sent"], :>=, 1
    post "#{GESTES}/conversion_value_emails", as: :json, headers: MEME_ORIGINE
    assert_equal 0, response.parsed_body["sent"]
    get LISTE
    assert_equal 0, response.parsed_body.dig("administratif_membres", "envois", "valeur")
  end

  test "promouvoir : les contacts promouvables du hub, jamais ceux d'un autre hub" do
    admin!
    ici = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    sans_email = Contact.create!(hub: @hub, kind: "person", first_name: "Sans", last_name: "Adresse")
    deja_membre = Contact.create!(hub: @hub, kind: "person", first_name: "Deja", last_name: "Membre", email: members(:one_member).email)
    ailleurs = Contact.create!(hub: @autre, kind: "person", first_name: "Nuria", last_name: "Exemple", email: "nuria@exemple.org")

    get "#{LISTE}/contacts"
    corps = response.parsed_body["administratif_promotion"]
    assert_equal true, corps["admin"]
    ids = corps["contacts"].map { _1["id"] }
    assert_includes ids, ici.id
    assert_not_includes ids, sans_email.id, "sans e-mail : pas promouvable"
    assert_not_includes ids, deja_membre.id, "un contact dont l'e-mail est celui d'un membre du hub l'est déjà"
    assert_not_includes ids, ailleurs.id
    assert_equal({ "id" => ici.id, "nom" => "Léa EXEMPLE", "email" => "lea@exemple.org" }, corps["contacts"].find { _1["id"] == ici.id })
    assert_equal [ MembershipFeeCampaign::PERIOD_END, Date.current ].max.iso8601, corps["offerte_jusqu_au"]

    assert_no_difference -> { MemberEnrollment.count } do
      post "#{GESTES}/promote_contacts", params: { contact_ids: [ ailleurs.id ] }, as: :json, headers: MEME_ORIGINE
    end
    assert_response :unprocessable_content
    assert_equal "none_promoted", response.parsed_body.dig("error", "code")

    assert_difference -> { @hub.member_enrollments.count }, 1 do
      post "#{GESTES}/promote_contacts", params: { contact_ids: [ ici.id, ailleurs.id ], send_welcome: false }, as: :json, headers: MEME_ORIGINE
    end
    assert_equal 1, response.parsed_body["promoted"]
    assert_equal Date.parse(corps["offerte_jusqu_au"]), @hub.member_enrollments.find_by(member: ici.reload.member).membership_fees.sole.ends_on
    get "#{LISTE}/contacts"
    assert_not_includes response.parsed_body.dig("administratif_promotion", "contacts").map { _1["id"] }, ici.id
  end

  test "le barème : la liste du hub, un montant illisible refusé (jamais 0 €), une période commencée gardée" do
    admin!
    commence = tarif(Date.new(2026, 1, 1))
    ailleurs = tarif(Date.new(2099, 1, 1), hub: @autre)

    get "#{LISTE}/fee-scale"
    corps = response.parsed_body["administratif_bareme"]
    assert_equal true, corps["admin"]
    ligne = corps["lignes"].find { _1["id"] == commence.id }
    assert_equal({ "cle" => "adherent", "libelle" => ::Administratio::MembresVue.libelle_type("adherent") }, ligne["type"])
    assert_equal [ 20_00, "2026-01-01", nil, true ], ligne.values_at("montant_cents", "du", "au", "commencee")
    assert_not_includes corps["lignes"].map { _1["id"] }, ailleurs.id
    assert_equal "#{Date.current.year + 1}-01-01", corps.dig("nouvelle", "du")
    assert_equal MemberEnrollment::MEMBERSHIP_TYPES, corps.dig("options", "types").map { _1["cle"] }

    %w[abc 20,5,0 -].each do |illisible|
      assert_no_difference -> { MembershipFeeRate.count } do
        post BAREME, params: { membership_type: "adherent", valid_from: "2099-01-01", amount_euros: illisible }, as: :json, headers: MEME_ORIGINE
      end
      assert_response :unprocessable_content
      assert_equal "invalid_amount", response.parsed_body.dig("error", "code"), illisible
    end

    post BAREME, params: { membership_type: "adherent", valid_from: "2099-01-01", amount_euros: "20,50" }, as: :json, headers: MEME_ORIGINE
    assert_response :created
    assert_equal 20_50, response.parsed_body.dig("rate", "amount_cents")

    delete "#{BAREME}/#{commence.id}", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert MembershipFeeRate.exists?(commence.id)

    delete "#{BAREME}/#{ailleurs.id}", as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert MembershipFeeRate.exists?(ailleurs.id)
  end

  test "décider une demande : date ISO seulement, une demande d'un autre hub est introuvable" do
    admin!
    d = demande
    ailleurs = demande(hub: @autre)

    patch "#{DEMANDES}/#{d.id}/accept", params: { effective_on: "15/06/2026" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert d.reload.pending?

    patch "#{DEMANDES}/#{ailleurs.id}/accept", params: { effective_on: "2026-06-15" }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert ailleurs.reload.pending?

    patch "#{DEMANDES}/#{d.id}/accept", params: { effective_on: "2026-06-15" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "effectif", d.member_enrollment.reload.membership_type
  end

  test "v1 : les mêmes gestes sont réservés aux admins du hub, et un montant illisible n'est plus enregistré à 0 €" do
    membre_simple!
    d = demande
    adhesion("offerte@exemple.org", offerte: true)
    assert_no_emails do
      post fee_campaign_administratio_members_path
      assert_redirected_to administratio_members_path
      post conversion_value_emails_administratio_members_path
      post conversion_invitations_administratio_members_path
    end
    get from_contacts_administratio_members_path
    assert_redirected_to administratio_members_path
    patch accept_administratio_effectif_request_path(d), params: { effective_on: "2026-06-15" }
    assert d.reload.pending?
    assert_no_difference -> { MembershipFeeRate.count } do
      post administratio_membership_fee_rates_path, params: { membership_fee_rate: { membership_type: "adherent", valid_from: "2099-01-01", amount_euros: "30" } }
    end
    assert_redirected_to administratio_membership_fee_rates_path
    get administratio_membership_fee_rates_path
    assert_redirected_to "/app/administration/members/fee-scale"

    admin!
    assert_no_difference -> { MembershipFeeRate.count } do
      post administratio_membership_fee_rates_path, params: { membership_fee_rate: { membership_type: "adherent", valid_from: "2099-01-01", amount_euros: "trente" } }
    end
    assert_response :unprocessable_entity
    patch accept_administratio_effectif_request_path(d), params: { effective_on: "pas une date" }
    assert d.reload.pending?
  end

  # Revue compta #104 : la campagne ne s'adresse qu'aux adhésions en cours,
  # et le compte affiché est exactement ce que l'envoi enverrait.
  test "campagne : un membre sorti avant la fin de la période ne reçoit ni cotisation ni lien, et n'est pas compté" do
    admin!
    tarif(Date.new(2026, 1, 1))
    reste = adhesion("reste@exemple.org")
    sorti = adhesion("sorti@exemple.org")
    sorti.update!(left_on: Date.new(2026, 3, 1), leave_reason: "demission")
    inactif = adhesion("inactif@exemple.org")
    inactif.update_column(:status, "inactive")
    part_apres = adhesion("part-apres@exemple.org")
    part_apres.update!(left_on: Date.new(2027, 2, 1), leave_reason: "demission")

    attendus = MembershipFeeCampaign.new(@hub).cibles.map(&:first)
    assert_includes attendus, reste
    assert_includes attendus, part_apres
    assert_not_includes attendus, sorti
    assert_not_includes attendus, inactif

    get LISTE
    annonce = response.parsed_body.dig("administratif_membres", "envois", "campagne", "nombre")
    assert_equal attendus.size, annonce

    post "#{GESTES}/fee_campaign", as: :json, headers: MEME_ORIGINE
    assert_equal annonce, response.parsed_body["sent"], "le nombre annoncé est celui qui part"
    assert_empty sorti.membership_fees.reload
    assert_empty inactif.membership_fees.reload
    assert_equal 1, reste.membership_fees.reload.pending.count
    get LISTE
    assert_equal 0, response.parsed_body.dig("administratif_membres", "envois", "campagne", "nombre")
  end

  test "campagne : chaque adhésion paie le barème de SA structure, jamais celui de la structure par défaut" do
    admin!
    defaut = Structure.default_for(@hub)
    autre = structures(:yggdrasil)
    MembershipFeeRate.create!(hub: @hub, structure: defaut, membership_type: "adherent", amount_cents: 20_00, valid_from: Date.new(2026, 1, 1))
    MembershipFeeRate.create!(hub: @hub, structure: autre, membership_type: "adherent", amount_cents: 12_00, valid_from: Date.new(2026, 1, 1))
    chez_defaut = adhesion("defaut@exemple.org")
    chez_autre = adhesion("autre@exemple.org")
    chez_autre.update!(structure: autre)

    post "#{GESTES}/fee_campaign", as: :json, headers: MEME_ORIGINE
    assert_response :success
    fee = chez_autre.membership_fees.reload.pending.sole
    assert_equal 12_00, fee.amount_cents
    assert_equal autre, fee.structure
    assert_equal 12_00, fee.payments.sole.amount_cents
    assert_equal 20_00, chez_defaut.membership_fees.reload.pending.sole.amount_cents
  end

  test "campagne : une structure sans barème ne reçoit pas de demande (pas de repli sur le défaut)" do
    admin!
    MembershipFeeRate.create!(hub: @hub, structure: Structure.default_for(@hub), membership_type: "adherent", amount_cents: 20_00, valid_from: Date.new(2026, 1, 1))
    sans = adhesion("sans-bareme@exemple.org")
    sans.update!(structure: structures(:yggdrasil))
    assert_not_includes MembershipFeeCampaign.new(@hub).cibles.map(&:first), sans
    post "#{GESTES}/fee_campaign", as: :json, headers: MEME_ORIGINE
    assert_empty sans.membership_fees.reload
  end
end
