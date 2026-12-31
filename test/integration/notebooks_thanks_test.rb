require "test_helper"

# 2026-10-23 — « Remercier Patrick » au bas d'un carnet (Michael) : 0,1 Semos du
# lecteur vers les auteurs, à parts égales, une fois par lecteur et par carnet.
class NotebooksThanksTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 23, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @reader = members(:one_member)
    @patrick = members(:two_member)
    @patrick.update!(name: "Patrick Lambert")
    @reader_wallet = Semos::Wallet.activate!(@reader, accepted_version: SemosCharter::VERSION)
    @patrick_wallet = Semos::Wallet.activate!(@patrick, accepted_version: SemosCharter::VERSION)
  end

  teardown do
    MySemisto::AuthThrottle.reset!
    travel_back
  end

  def sign_in_portal(member = @reader) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def notebook!(authors)
    notebook = @hub.notebooks.new(created_by: users(:one))
    notebook.apply({ title: "La greffe" }, pdf: fixture_file_upload("document.pdf", "application/pdf"),
                 author_ids: authors.map(&:id), publish: true)
    notebook
  end

  def author!(name, wallet: true)
    member = Member.create!(email: "#{name.parameterize}-#{SecureRandom.hex(2)}@example.com", name: name, locale: "fr",
                            portal_enabled: true, portal_enabled_at: Time.current)
    MemberEnrollment.create!(member: member, hub: @hub, structure: member_enrollments(:two_wallonie).structure, status: "active")
    Semos::Wallet.activate!(member, accepted_version: SemosCharter::VERSION) if wallet
    member
  end

  def balance(member) = SemosAccount.wallet_of(member).reload.balance_cents

  test "le lecteur remercie Patrick : 0,1 Semos part, Patrick est prévenu, une seule fois" do
    notebook = notebook!([ @patrick ])
    sign_in_portal
    get "/my/notebooks/#{notebook.id}"
    assert_select "[data-testid=notebook-thank] button", text: /Remercier Patrick/
    before_reader, before_patrick = balance(@reader), balance(@patrick)

    assert_enqueued_email_with MySemistoMailer, :semos_received, params: nil, args: ->(args) { args.first[:member] == @patrick } do
      post "/my/notebooks/#{notebook.id}/thank"
    end
    assert_redirected_to "/my/notebooks/#{notebook.id}#merci"
    assert_equal before_reader - 10, balance(@reader)
    assert_equal before_patrick + 10, balance(@patrick)
    entry = SemosEntry.where(kind: "transfer").last
    assert_equal "Merci pour le carnet « La greffe »", entry.memo

    follow_redirect!
    assert_select "[data-testid=notebook-thanked]", text: /Tu as remercié Patrick/
    assert_select "[data-testid=notebook-thank]", 0
    assert_select "[data-testid=notebook-thanks-count]", text: "1 merci reçu"

    assert_no_difference -> { SemosEntry.count } do
      post "/my/notebooks/#{notebook.id}/thank"
    end
    assert_equal before_reader - 10, balance(@reader)
  end

  test "plusieurs auteurs se partagent le merci au centième ; un auteur sans portefeuille est sauté" do
    margot = author!("Margot Lenoir")
    camille = author!("Camille Delvaux")
    youssef = author!("Youssef Benali", wallet: false)
    notebook = notebook!([ @patrick, margot, camille, youssef ])
    sign_in_portal
    get "/my/notebooks/#{notebook.id}"
    assert_select "[data-testid=notebook-thank] button", text: "Remercier Patrick, Margot et Camille"

    befores = [ @patrick, margot, camille ].map { balance(_1) }
    post "/my/notebooks/#{notebook.id}/thank"
    assert_equal [ 4, 3, 3 ], [ @patrick, margot, camille ].each_with_index.map { |m, i| balance(m) - befores[i] }
    assert_nil SemosAccount.wallet_of(youssef)
  end

  test "l'auteur ne se remercie pas lui-même ; sans portefeuille, on l'invite à l'activer" do
    own = notebook!([ @reader ])
    sign_in_portal
    get "/my/notebooks/#{own.id}"
    assert_select "[data-testid=notebook-thanks]", 0
    assert_no_difference -> { NotebookThank.count } do
      post "/my/notebooks/#{own.id}/thank"
    end

    other = notebook!([ @reader, @patrick ])
    NotebookThank.delete_all
    sign_in_portal(author!("Sans Portefeuille", wallet: false))
    get "/my/notebooks/#{other.id}"
    assert_select "[data-testid=notebook-thanks-no-wallet] a[href=?]", "/semos"
  end

  test "le partage : le reste va aux premiers auteurs" do
    assert_equal [ 10 ], NotebookThank.split(10, 1)
    assert_equal [ 5, 5 ], NotebookThank.split(10, 2)
    assert_equal [ 4, 3, 3 ], NotebookThank.split(10, 3)
    assert_equal [ 1 ] * 10 + [ 0 ], NotebookThank.split(10, 11)
  end

  test "un admin qui regarde à la place d'un membre ne remercie pas en son nom" do
    notebook = notebook!([ @patrick ])
    admin = users(:one)
    InterfaceGrant.create!(user: admin, interface: "contacto", hub: @hub)
    contact = @hub.contacts.create!(kind: "person", first_name: "One", last_name: "Membre", email: "one-contact@example.com", member: @reader)
    sign_in_as admin
    post switch_hub_path(@hub)
    post impersonate_contacto_contact_path(contact)
    get "/my/auth/verify", params: { token: Rack::Utils.parse_query(URI(response.location).query)["token"] }
    assert_no_difference -> { NotebookThank.count } do
      post "/my/notebooks/#{notebook.id}/thank"
    end
  end

  test "l'API compte les mercis d'un carnet" do
    notebook = notebook!([ @patrick ])
    NotebookThank.thank!(notebook, @reader)
    token = ApiToken.create!(user: users(:one), hub: @hub, name: "merci").raw_token
    get "/api/v1/hub_settings/notebooks/#{notebook.id}", headers: { "Authorization" => "Bearer #{token}" }
    assert_equal 1, JSON.parse(response.body).dig("notebook", "thanks")
  end
end
