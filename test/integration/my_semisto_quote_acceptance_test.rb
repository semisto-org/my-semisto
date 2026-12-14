require "test_helper"

# VAGUE DEVIS, côté PORTEUR (réponses 1 et 2 de Michael) — « Un courriel avec un
# lien vers sa page », et « les deux chemins ouverts » pour l'accord.
#
# Ce banc tient surtout la chose délicate : LE PORTEUR N'EST PAS MEMBRE DE
# L'ASBL. Le gate du portail était l'adhésion ; un client qui fait dessiner son
# jardin n'adhère pas à l'association pour lire son plan. La seconde porte
# (porter un projet design) devait donc s'ouvrir SANS ouvrir le reste — l'annuaire
# des membres, l'Academy et la pépinière ne le regardent pas.
class MySemistoQuoteAcceptanceTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @designer = users(:one)
    Membership.find_or_create_by!(user: @designer, hub: @hub).update!(role: "admin")
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @designer, access: "all_access")

    # Le porteur : un contact du CRM rapproché d'un Member — SANS adhésion.
    @member = Member.for_email!("jean@example.org", name: "Jean Dupont")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Dupont",
                                     email: "jean@example.org", member: @member)
    ProjectHolder.create!(project: @design, contact: @contact, primary: true)

    @quote_recording = Recording.compose!(
      bucket: @design, creator: @designer, title: "Devis Griants",
      recordable: Quote.new(status: "sent", vat_rate: "21", version: 1,
                            deposit_percent: 50, valid_until: Date.current + 60, sent_on: Date.current)
    )
    Recording.compose!(bucket: @design, creator: @designer, parent: @quote_recording, title: "Plants",
                       recordable: QuoteLine.new(description: "Plants", quantity: 10, unit_price_cents: 1_200))
  end

  def sign_in_holder
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
  end

  # ── La porte ─────────────────────────────────────────────────────────────
  test "holding a garden opens the portal, membership or not" do
    assert_not @member.asbl_member?, "le porteur n'adhère à rien"
    assert @member.design_holder?
    assert @member.portal_reachable?

    sign_in_holder
    get "/my/designs/#{@design.id}"

    assert_response :success
    assert_select "[data-testid=design-quotes]"
  end

  test "a member of nothing at all stays out" do
    orphelin = Member.for_email!("inconnu@example.org", name: "Inconnu")

    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(orphelin) }
    get "/my/designs/#{@design.id}"

    assert_redirected_to "/my/login"
  end

  test "a holder who is not an ASBL member sees his garden and nothing else" do
    sign_in_holder

    # L'accueil du portail parle Academy, pépinière et wallet : il atterrit
    # directement sur son jardin.
    get "/my"
    assert_redirected_to "/my/designs"

    # Et les espaces réservés aux membres se refusent, URL tapée à la main comprise.
    %w[/my/directory /my/academy /my/nursery /my/database].each do |chemin|
      get chemin
      assert_redirected_to "/my/designs", "#{chemin} n'est pas à lui"
    end
  end

  test "an ASBL member keeps the whole portal" do
    @hub.member_enrollments.create!(member: @member, membership_type: "adherent", joined_on: Date.current)

    sign_in_holder
    get "/my"
    assert_redirected_to "/app/member", "l'accueil du membre est dans l'app, il n'est plus renvoyé vers son jardin"
    get "/my/directory"
    assert_redirected_to "/app/member/directory"
  end

  # ── La proposition ───────────────────────────────────────────────────────
  test "the holder reads his proposal in full, with its terms" do
    Structure.default_for(@hub)&.update!(name: "Semisto ASBL", enterprise_number: "0790.631.657",
                                         address: "Rue des Griants 4\n5530 Yvoir",
                                         terms_url: "https://www.semisto.org/fr/conditions-generales")
    sign_in_holder

    get "/my/designs/#{@design.id}"

    assert_select "[data-testid=holder-quote-#{@quote_recording.id}]" do
      assert_select "span", text: /Plants/
      assert_select "dd", text: /145,20/   # 120 € HT + 21 %
      assert_select "dd", text: /72,60/    # acompte 50 %
    end
    assert_select "[data-testid=holder-quote-accept-#{@quote_recording.id}]"
  end

  test "a draft is never shown to the holder" do
    @quote_recording.recordable.update!(status: "draft")
    sign_in_holder

    get "/my/designs/#{@design.id}"

    assert_select "[data-testid=design-quotes]", count: 0,
                  message: "on ne fait pas espérer un prix qui n'est pas arrêté"
  end

  # ── L'acceptation ────────────────────────────────────────────────────────
  test "the holder accepts from his page, and the revenue lands once" do
    sign_in_holder

    assert_difference -> { Revenue.count }, 1 do
      post "/my/designs/#{@design.id}/quotes/#{@quote_recording.id}/accept"
    end

    assert_redirected_to "/my/designs/#{@design.id}"
    quote = @quote_recording.reload.recordable.reload
    assert quote.accepted?
    assert_equal "holder", quote.accepted_via
    assert_equal "Jean Dupont", quote.accepted_by_name
    assert_equal Date.current, quote.accepted_on
    assert_equal 12_000, Revenue.find(quote.revenue_id).amount_excl_vat_cents

    get "/my/designs/#{@design.id}"
    assert_select "[data-testid=holder-quote-accepted-#{@quote_recording.id}]"
    assert_select "[data-testid=holder-quote-accept-#{@quote_recording.id}]", count: 0
  end

  test "accepting twice never bills twice" do
    sign_in_holder
    post "/my/designs/#{@design.id}/quotes/#{@quote_recording.id}/accept"

    assert_no_difference -> { Revenue.count } do
      post "/my/designs/#{@design.id}/quotes/#{@quote_recording.id}/accept"
    end
  end

  test "the acceptance reads on the team side too, and says it came from the holder" do
    sign_in_holder
    post "/my/designs/#{@design.id}/quotes/#{@quote_recording.id}/accept"

    sign_in_as @designer
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: @designer, hub: @hub, interface: "conceptio")
    get project_quote_path(@design, @quote_recording)

    assert_select "[data-testid=quote-accepted-on]", text: /Jean Dupont.*porteur/
  end

  test "a quote of a garden he does not hold is out of reach" do
    autre = Project.create!(hub: @hub, name: "Jardin d'ailleurs", kind: "design", creator: @designer, access: "all_access")
    devis = Recording.compose!(bucket: autre, creator: @designer, title: "Devis d'ailleurs",
                               recordable: Quote.new(status: "sent", vat_rate: "21", version: 1))
    sign_in_holder

    post "/my/designs/#{autre.id}/quotes/#{devis.id}/accept"

    assert_response :not_found
    assert_not devis.reload.recordable.accepted?
  end

  test "a quote from another design cannot be accepted through his own garden" do
    autre = Project.create!(hub: @hub, name: "Jardin d'ailleurs", kind: "design", creator: @designer, access: "all_access")
    devis = Recording.compose!(bucket: autre, creator: @designer, title: "Devis d'ailleurs",
                               recordable: Quote.new(status: "sent", vat_rate: "21", version: 1))
    sign_in_holder

    post "/my/designs/#{@design.id}/quotes/#{devis.id}/accept"

    assert_response :not_found
    assert_not devis.reload.recordable.accepted?
  end
end
