require "test_helper"

# v2 (A17) : les gestes de masse des Membres. Les demandes « devenir effectif »
# et les envois groupés sur la liste, la promotion de contacts et le barème des
# cotisations. Ces gestes écrivent à des dizaines de personnes au nom de l'ASBL
# (ou fixent ce que tous paieront) : réservés aux admins du hub, en v2 comme en
# v1 ; la lecture suit la v1 (la lentille), sauf les adresses des contacts.
class ApiMyAdministrationMembersBulkTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  LIST = "/api/v1/my/administration/members".freeze
  ACTIONS = "/api/v1/administratio/members".freeze
  RATE_SCALE = "/api/v1/administratio/membership_fee_rates".freeze
  REQUESTS = "/api/v1/administratio/full-member-requests".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # les pièces du décor sont datées de 2026
    @hub = hubs(:wallonie)
    @other_one = hubs(:catalunya)
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: user, interface: "administratio", hub: @hub)
  end

  def admin! = enter(users(:one))
  def simple_member! = enter(users(:two))

  def membership(email, hub: @hub, offerte: false)
    e = MemberEnrollment.create!(member: Member.create!(email: email, name: email.split("@").first.capitalize, locale: "fr"),
                                 hub: hub, status: "active", joined_on: Date.new(2026, 1, 1), membership_type: "adherent")
    if offerte
      e.membership_fees.create!(hub: hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)
    end
    e
  end

  def request(hub: @hub, motivation: nil)
    FullMemberRequest.create!(hub: hub, member_enrollment: membership("demande#{SecureRandom.hex(3)}@exemple.org", hub: hub),
                            status: "pending", motivation: motivation)
  end

  def rate(start, hub: @hub, amount: 20_00)
    MembershipFeeRate.create!(hub: hub, membership_type: "adherent", amount_cents: amount, valid_from: start)
  end

  test "un membre non admin lit les demandes et le barème, mais aucun geste de masse ne passe" do
    simple_member!
    d = request(motivation: "Je m'engage")
    membership("offerte@exemple.org", offerte: true)
    started = rate(Date.new(2026, 1, 1))
    future = rate(Date.new(2099, 1, 1))
    rate(Date.new(2099, 1, 1), hub: @other_one, amount: 99_00)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")

    get LIST
    body = response.parsed_body["administration_members"]
    assert_equal false, body["admin"]
    assert_nil body["sendings"], "les comptes des envois ne servent qu'à qui peut envoyer"
    assert_equal "Je m'engage", body["requests"].find { _1["id"] == d.id }["motivation"]

    get "#{LIST}/contacts"
    assert_response :success
    body = response.parsed_body["administration_promotion"]
    assert_equal false, body["admin"]
    assert_nil body["contacts"], "les adresses des contacts ne sortent pas pour qui ne peut pas promouvoir"
    assert body["bar"]

    get "#{LIST}/fee-scale"
    body = response.parsed_body["administration_rate_scale"]
    assert_equal false, body["admin"]
    assert_equal [ future.id, started.id ], body["rows"].map { _1["id"] }, "le barème du hub seul, jamais celui d'un autre hub"

    assert_no_emails do
      assert_no_changes -> { [ MemberEnrollment.count, MembershipFeeRate.count, d.reload.status ] } do
        post "#{ACTIONS}/promote_contacts", params: { contact_ids: [ contact.id ], send_welcome: true }, as: :json, headers: SAME_ORIGIN
        assert_response :forbidden
        %w[fee_campaign conversion_value_emails conversion_invitations].each do |sending|
          post "#{ACTIONS}/#{sending}", as: :json, headers: SAME_ORIGIN
          assert_response :forbidden, sending
        end
        post RATE_SCALE, params: { membership_type: "adherent", valid_from: "2099-06-01", amount_euros: "30" }, as: :json, headers: SAME_ORIGIN
        assert_response :forbidden
        delete "#{RATE_SCALE}/#{future.id}", as: :json, headers: SAME_ORIGIN
        assert_response :forbidden
        patch "#{REQUESTS}/#{d.id}/accept", params: { effective_on: "2026-06-15" }, as: :json, headers: SAME_ORIGIN
        assert_response :forbidden
        patch "#{REQUESTS}/#{d.id}/decline", as: :json, headers: SAME_ORIGIN
        assert_response :forbidden
      end
    end
  end

  test "un admin voit les demandes du hub seul, la prochaine AG et ce que chaque envoi toucherait" do
    admin!
    d = request(motivation: "Je m'engage")
    elsewhere = request(hub: @other_one)
    membership("offerte@exemple.org", offerte: true)
    GeneralAssembly.create!(hub: @hub, held_on: Date.current + 30, title: "AG")

    get LIST
    body = response.parsed_body["administration_members"]
    assert_equal true, body["admin"]
    ids = body["requests"].map { _1["id"] }
    assert_includes ids, d.id
    assert_not_includes ids, elsewhere.id
    assert_equal Date.current.iso8601, body["requests"].find { _1["id"] == d.id }["requested_on"]
    assert_equal (Date.current + 30).iso8601, body["next_ag"]
    sendings = body["sendings"]
    assert_equal "2026-12-31", sendings.dig("campagne", "until_date")
    assert_operator sendings["value"], :>=, 1
    assert_equal 0, sendings["invitation"]
  end

  test "les envois groupés d'un admin : idempotents, une relance n'envoie rien deux fois" do
    admin!
    membership("offerte@exemple.org", offerte: true)
    post "#{ACTIONS}/conversion_value_emails", as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_operator response.parsed_body["sent"], :>=, 1
    post "#{ACTIONS}/conversion_value_emails", as: :json, headers: SAME_ORIGIN
    assert_equal 0, response.parsed_body["sent"]
    get LIST
    assert_equal 0, response.parsed_body.dig("administration_members", "sendings", "value")
  end

  test "promouvoir : les contacts promouvables du hub, jamais ceux d'un autre hub" do
    admin!
    here = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    without_email = Contact.create!(hub: @hub, kind: "person", first_name: "Sans", last_name: "Adresse")
    already_member = Contact.create!(hub: @hub, kind: "person", first_name: "Deja", last_name: "Membre", email: members(:one_member).email)
    elsewhere = Contact.create!(hub: @other_one, kind: "person", first_name: "Nuria", last_name: "Exemple", email: "nuria@exemple.org")

    get "#{LIST}/contacts"
    body = response.parsed_body["administration_promotion"]
    assert_equal true, body["admin"]
    ids = body["contacts"].map { _1["id"] }
    assert_includes ids, here.id
    assert_not_includes ids, without_email.id, "sans e-mail : pas promouvable"
    assert_not_includes ids, already_member.id, "un contact dont l'e-mail est celui d'un membre du hub l'est déjà"
    assert_not_includes ids, elsewhere.id
    assert_equal({ "id" => here.id, "name" => "Léa EXEMPLE", "email" => "lea@exemple.org" }, body["contacts"].find { _1["id"] == here.id })
    assert_equal [ MembershipFeeCampaign::PERIOD_END, Date.current ].max.iso8601, body["offered_until"]

    assert_no_difference -> { MemberEnrollment.count } do
      post "#{ACTIONS}/promote_contacts", params: { contact_ids: [ elsewhere.id ] }, as: :json, headers: SAME_ORIGIN
    end
    assert_response :unprocessable_content
    assert_equal "none_promoted", response.parsed_body.dig("error", "code")

    assert_difference -> { @hub.member_enrollments.count }, 1 do
      post "#{ACTIONS}/promote_contacts", params: { contact_ids: [ here.id, elsewhere.id ], send_welcome: false }, as: :json, headers: SAME_ORIGIN
    end
    assert_equal 1, response.parsed_body["promoted"]
    assert_equal Date.parse(body["offered_until"]), @hub.member_enrollments.find_by(member: here.reload.member).membership_fees.sole.ends_on
    get "#{LIST}/contacts"
    assert_not_includes response.parsed_body.dig("administration_promotion", "contacts").map { _1["id"] }, here.id
  end

  test "le barème : la liste du hub, un montant illisible refusé (jamais 0 €), une période commencée gardée" do
    admin!
    started = rate(Date.new(2026, 1, 1))
    elsewhere = rate(Date.new(2099, 1, 1), hub: @other_one)

    get "#{LIST}/fee-scale"
    body = response.parsed_body["administration_rate_scale"]
    assert_equal true, body["admin"]
    row = body["rows"].find { _1["id"] == started.id }
    assert_equal({ "key" => "adherent", "label" => ::Administratio::MembersView.type_label("adherent") }, row["type"])
    assert_equal [ 20_00, "2026-01-01", nil, true ], row.values_at("amount_cents", "from", "until", "started")
    assert_not_includes body["rows"].map { _1["id"] }, elsewhere.id
    assert_equal "#{Date.current.year + 1}-01-01", body.dig("news_item", "from")
    assert_equal MemberEnrollment::MEMBERSHIP_TYPES, body.dig("options", "types").map { _1["key"] }

    %w[abc 20,5,0 -].each do |unreadable|
      assert_no_difference -> { MembershipFeeRate.count } do
        post RATE_SCALE, params: { membership_type: "adherent", valid_from: "2099-01-01", amount_euros: unreadable }, as: :json, headers: SAME_ORIGIN
      end
      assert_response :unprocessable_content
      assert_equal "invalid_amount", response.parsed_body.dig("error", "code"), unreadable
    end

    post RATE_SCALE, params: { membership_type: "adherent", valid_from: "2099-01-01", amount_euros: "20,50" }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    assert_equal 20_50, response.parsed_body.dig("rate", "amount_cents")

    delete "#{RATE_SCALE}/#{started.id}", as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert MembershipFeeRate.exists?(started.id)

    delete "#{RATE_SCALE}/#{elsewhere.id}", as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    assert MembershipFeeRate.exists?(elsewhere.id)
  end

  test "décider une demande : date ISO seulement, une demande d'un autre hub est introuvable" do
    admin!
    d = request
    elsewhere = request(hub: @other_one)

    patch "#{REQUESTS}/#{d.id}/accept", params: { effective_on: "15/06/2026" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert d.reload.pending?

    patch "#{REQUESTS}/#{elsewhere.id}/accept", params: { effective_on: "2026-06-15" }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    assert elsewhere.reload.pending?

    patch "#{REQUESTS}/#{d.id}/accept", params: { effective_on: "2026-06-15" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "effectif", d.member_enrollment.reload.membership_type
  end

  test "v1 : les mêmes gestes sont réservés aux admins du hub, et un montant illisible n'est plus enregistré à 0 €" do
    simple_member!
    d = request
    membership("offerte@exemple.org", offerte: true)
    assert_no_emails do
      post fee_campaign_administratio_members_path
      assert_redirected_to administratio_members_path
      post conversion_value_emails_administratio_members_path
      post conversion_invitations_administratio_members_path
    end
    get from_contacts_administratio_members_path
    assert_redirected_to administratio_members_path
    patch accept_administratio_full_member_request_path(d), params: { effective_on: "2026-06-15" }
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
    patch accept_administratio_full_member_request_path(d), params: { effective_on: "pas une date" }
    assert d.reload.pending?
  end

  # Revue compta #104 : la campagne ne s'adresse qu'aux adhésions en cours,
  # et le compte affiché est exactement ce que l'envoi enverrait.
  test "campagne : un membre sorti avant la fin de la période ne reçoit ni cotisation ni lien, et n'est pas compté" do
    admin!
    rate(Date.new(2026, 1, 1))
    remainder = membership("reste@exemple.org")
    exited = membership("sorti@exemple.org")
    exited.update!(left_on: Date.new(2026, 3, 1), leave_reason: "demission")
    inactive = membership("inactif@exemple.org")
    inactive.update_column(:status, "inactive")
    part_after = membership("part-apres@exemple.org")
    part_after.update!(left_on: Date.new(2027, 2, 1), leave_reason: "demission")

    expected = MembershipFeeCampaign.new(@hub).targets.map(&:first)
    assert_includes expected, remainder
    assert_includes expected, part_after
    assert_not_includes expected, exited
    assert_not_includes expected, inactive

    get LIST
    announcement = response.parsed_body.dig("administration_members", "sendings", "campagne", "number")
    assert_equal expected.size, announcement

    post "#{ACTIONS}/fee_campaign", as: :json, headers: SAME_ORIGIN
    assert_equal announcement, response.parsed_body["sent"], "le nombre annoncé est celui qui part"
    assert_empty exited.membership_fees.reload
    assert_empty inactive.membership_fees.reload
    assert_equal 1, remainder.membership_fees.reload.pending.count
    get LIST
    assert_equal 0, response.parsed_body.dig("administration_members", "sendings", "campagne", "number")
  end

  test "campagne : chaque adhésion paie le barème de SA structure, jamais celui de la structure par défaut" do
    admin!
    default = Structure.default_for(@hub)
    other = structures(:yggdrasil)
    MembershipFeeRate.create!(hub: @hub, structure: default, membership_type: "adherent", amount_cents: 20_00, valid_from: Date.new(2026, 1, 1))
    MembershipFeeRate.create!(hub: @hub, structure: other, membership_type: "adherent", amount_cents: 12_00, valid_from: Date.new(2026, 1, 1))
    at_default = membership("defaut@exemple.org")
    at_other = membership("autre@exemple.org")
    at_other.update!(structure: other)

    post "#{ACTIONS}/fee_campaign", as: :json, headers: SAME_ORIGIN
    assert_response :success
    fee = at_other.membership_fees.reload.pending.sole
    assert_equal 12_00, fee.amount_cents
    assert_equal other, fee.structure
    assert_equal 12_00, fee.payments.sole.amount_cents
    assert_equal 20_00, at_default.membership_fees.reload.pending.sole.amount_cents
  end

  test "campagne : une structure sans barème ne reçoit pas de demande (pas de repli sur le défaut)" do
    admin!
    MembershipFeeRate.create!(hub: @hub, structure: Structure.default_for(@hub), membership_type: "adherent", amount_cents: 20_00, valid_from: Date.new(2026, 1, 1))
    without = membership("sans-bareme@exemple.org")
    without.update!(structure: structures(:yggdrasil))
    assert_not_includes MembershipFeeCampaign.new(@hub).targets.map(&:first), without
    post "#{ACTIONS}/fee_campaign", as: :json, headers: SAME_ORIGIN
    assert_empty without.membership_fees.reload
  end
end
